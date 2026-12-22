-- Heatline: drawing on the world map. One pin the size of the map canvas
-- holds the heat dots, the map darkening and the track of a chosen activity.
local _, ns = ...
local HL = ns.HL
local Grid = ns.Grid
local L = ns.L

local floor, max, min, log = math.floor, math.max, math.min, math.log

HL.DOT_TEXTURE = "Interface\\AddOns\\Heatline\\media\\Dot"
HL.MAX_BINS = 4000        -- most heat dots drawn at once
HL.DOT_OVERLAP = 2.6      -- a dot is this many bins wide, so neighbours melt together
HL.TOP_PERCENTILE = 0.97  -- the colour scale tops out here

---------------------------------------------------------------------------
-- Colours: stops { at, r, g, b } from cold (rarely) to hot (all the time)
---------------------------------------------------------------------------
HL.PALETTES = {
    ember = { name = "Ember", stops = {
        { 0.00, 0.45, 0.05, 0.55 },
        { 0.30, 0.95, 0.10, 0.15 },
        { 0.60, 1.00, 0.45, 0.05 },
        { 0.85, 1.00, 0.85, 0.25 },
        { 1.00, 1.00, 1.00, 0.90 },
    } },
    ice = { name = "Ice", stops = {
        { 0.00, 0.10, 0.15, 0.65 },
        { 0.45, 0.10, 0.50, 1.00 },
        { 0.80, 0.45, 0.90, 1.00 },
        { 1.00, 1.00, 1.00, 1.00 },
    } },
    jade = { name = "Jade", stops = {
        { 0.00, 0.05, 0.30, 0.30 },
        { 0.50, 0.15, 0.80, 0.55 },
        { 0.85, 0.65, 1.00, 0.70 },
        { 1.00, 1.00, 1.00, 0.90 },
    } },
}
HL.PALETTE_ORDER = { "ember", "ice", "jade" }

function HL.PaletteColor(name, t)
    local stops = (HL.PALETTES[name] or HL.PALETTES.ember).stops
    if t <= stops[1][1] then return stops[1][2], stops[1][3], stops[1][4] end
    for i = 2, #stops do
        local b = stops[i]
        if t <= b[1] then
            local a = stops[i - 1]
            local f = (t - a[1]) / (b[1] - a[1])
            return a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f, a[4] + (b[4] - a[4]) * f
        end
    end
    local s = stops[#stops]
    return s[2], s[3], s[4]
end

-- 0-1 on a log scale, so a road walked 3 times and one walked 300 times both show
function HL.HeatLevel(v, top)
    if top <= 1 then return 1 end
    return min(1, log(1 + v) / log(1 + top))
end

---------------------------------------------------------------------------
-- Which heat grids show on a map: its own and those of the maps inside it
---------------------------------------------------------------------------
function HL:Descendants(mapID)
    local set = {}
    if C_Map and C_Map.GetMapChildrenInfo then
        local ok, kids = pcall(C_Map.GetMapChildrenInfo, mapID, nil, true)
        if ok and type(kids) == "table" then
            for _, k in ipairs(kids) do
                if k.mapID and k.mapID ~= mapID then set[k.mapID] = true end
            end
        end
    end
    return set
end

-- Where map `child` lies on map `parent`: { left, right, top, bottom } or nil
function HL:RectOn(child, parent)
    if not (C_Map and C_Map.GetMapRectOnMap) then return end
    local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, child, parent)
    if ok and HL.Num(l) and HL.Num(r) and HL.Num(t) and HL.Num(b) and r > l and b > t then
        return { l, r, t, b }
    end
end

---------------------------------------------------------------------------
-- Filters: which heat to show
---------------------------------------------------------------------------
function HL:FilterActive()
    return self.db.filterRange ~= "all" or self.db.filterMode ~= "all"
end

-- Start of the time range (time()), nil for all time
function HL:RangeStart(range, now)
    now = now or time()
    if range == "7d" then return now - 7 * 86400 end
    if range == "30d" then return now - 30 * 86400 end
    if range == "today" then
        local d = date("*t", now)
        d.hour, d.min, d.sec = 0, 0, 0
        return time(d)
    end
end

-- Heat grids by map for the filters set. All time: the saved grids (per
-- way of travel: their byMode grids, recorded since Heatline 0.2). A time
-- range: grids drawn from the tracks of the activities in it. Kept until
-- the data or the filters change.
function HL:HeatGrids()
    if not self:FilterActive() then return self.char.maps end
    local db = self.db
    local key = db.filterRange .. "|" .. db.filterMode .. "|" .. self.dataVersion .. "|" .. HL.DayKey(time())
    local cache = self.filterCache
    if cache and cache.key == key then return cache.grids end
    local grids = {}
    local mode = db.filterMode
    if db.filterRange == "all" then
        for mapID, e in pairs(self.char.maps) do
            local g = e.byMode and e.byMode[mode]
            if g and g.n > 0 then grids[mapID] = g end
        end
    else
        local from = self:RangeStart(db.filterRange) or 0
        local list = { self.char.current }
        for _, a in ipairs(self.char.activities) do list[#list + 1] = a end
        for _, a in ipairs(list) do
            if self:ActivityInRange(a, db.filterRange, from) then
                for _, seg in ipairs(a.segs or {}) do
                    local take = (mode == "all" and seg.mode ~= "taxi") or seg.mode == mode
                    if take and #seg.p >= 4 then
                        local g = grids[seg.map]
                        if not g then
                            local e = self.char.maps[seg.map]
                            local cols, rows
                            if e then cols, rows = e.cols, e.rows else cols, rows = Grid.Dims(self:MapYards(seg.map)) end
                            g = { cols = cols, rows = rows, cells = {}, n = 0 }
                            grids[seg.map] = g
                        end
                        local p, last = seg.p, nil
                        for i = 1, #p - 3, 2 do
                            last = Grid.Mark(g, p[i], p[i + 1], p[i + 2], p[i + 3], last)
                        end
                    end
                end
            end
        end
    end
    self.filterCache = { key = key, grids = grids }
    return grids
end

function HL:HeatSources(mapID)
    local out = {}
    local maps = self:HeatGrids()
    if maps[mapID] and maps[mapID].n > 0 then out[1] = { grid = maps[mapID] } end
    local kids = self:Descendants(mapID)
    for kid in pairs(kids) do
        local g = maps[kid]
        if g and g.n > 0 then
            local rect = self:RectOn(kid, mapID)
            if rect then out[#out + 1] = { grid = g, rect = rect } end
        end
    end
    return out, kids
end

---------------------------------------------------------------------------
-- Texture and line pools
---------------------------------------------------------------------------
local function Pool(parent, make)
    return { parent = parent, make = make, items = {}, used = 0 }
end
local function Take(pool)
    pool.used = pool.used + 1
    local it = pool.items[pool.used]
    if not it then
        it = pool.make(pool.parent)
        pool.items[pool.used] = it
    end
    it:Show()
    return it
end
local function Begin(pool) pool.used = 0 end
local function Done(pool)
    for i = pool.used + 1, #pool.items do pool.items[i]:Hide() end
end
HL.Pool, HL.Take, HL.Begin, HL.Done = Pool, Take, Begin, Done

---------------------------------------------------------------------------
-- The pin
---------------------------------------------------------------------------
HeatlinePinMixin = CreateFromMixins and MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}
local Pin = HeatlinePinMixin

function Pin:OnLoad()
    self:SetIgnoreGlobalPinScale(true)
    self:UseFrameLevelType("PIN_FRAME_LEVEL_MAP_HIGHLIGHT")
    self.dim = self:CreateTexture(nil, "BACKGROUND")
    self.dim:SetAllPoints(self)
    self.dim:SetColorTexture(0, 0, 0, 1)
    self.dim:Hide()
    self.heat = Pool(self, function(p)
        local t = p:CreateTexture(nil, "ARTWORK")
        t:SetTexture(HL.DOT_TEXTURE)
        t:SetBlendMode("ADD")
        return t
    end)
    self.lines = Pool(self, function(p)
        local l = p:CreateLine(nil, "OVERLAY")
        l:SetColorTexture(1, 1, 1, 1)
        return l
    end)
    self.explore = Pool(self, function(p)
        local b = CreateFrame("Button", nil, p)
        b.ring = b:CreateTexture(nil, "OVERLAY", nil, 3)
        b.ring:SetAllPoints()
        b.ring:SetTexture(HL.DOT_TEXTURE)
        b.ring:SetVertexColor(0.05, 0.05, 0.07, 0.9)
        b.core = b:CreateTexture(nil, "OVERLAY", nil, 4)
        b.core:SetPoint("CENTER")
        b.core:SetTexture(HL.DOT_TEXTURE)
        b.mark = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.mark:SetPoint("CENTER", 0, 0)
        b.mark:SetText("?")
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(HL.Explore:AreaName(self.area))
            GameTooltip:AddLine(L["Not discovered yet"], 1, 1, 1)
            GameTooltip:AddLine(L["Click: guide me here"], 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetScript("OnClick", function(self)
            HL.Explore:Start({ zone = self.mapID }, { map = self.mapID, a = self.area })
        end)
        return b
    end)
    self.dots = Pool(self, function(p)
        local t = p:CreateTexture(nil, "OVERLAY", nil, 2)
        t:SetTexture(HL.DOT_TEXTURE)
        return t
    end)
end

function Pin:OnAcquired()
    self:SetPosition(0.5, 0.5)
    self:OnCanvasSizeChanged()
end

function Pin:OnCanvasSizeChanged()
    local map = self:GetMap()
    self:SetSize(map:DenormalizeHorizontalSize(1), map:DenormalizeVerticalSize(1))
end

function Pin:OnCanvasScaleChanged()
    self:Draw()
end

function Pin:Clear()
    Begin(self.explore) Done(self.explore)
    Begin(self.heat) Done(self.heat)
    Begin(self.lines) Done(self.lines)
    Begin(self.dots) Done(self.dots)
    self.dim:Hide()
end

function Pin:Draw()
    local map = self:GetMap()
    if not (map and HL.char and HL.db) then return end
    local mapID = map:GetMapID()
    local w = map:DenormalizeHorizontalSize(1)
    local h = map:DenormalizeVerticalSize(1)
    local scale = (map.GetCanvasScale and map:GetCanvasScale()) or 1
    if not mapID or not (w and w > 0 and h and h > 0) then self:Clear() return end
    self:SetSize(w, h)

    Begin(self.heat)
    local kids
    local drawn = 0
    if HL.db.heat then
        local sources
        sources, kids = HL:HeatSources(mapID)
        drawn = self:DrawHeat(sources, w, h, scale)
    end
    Done(self.heat)

    local dim = HL.db.heat and drawn > 0 and HL.db.dim or 0
    self.dim:SetAlpha(dim / 100)
    self.dim:SetShown(dim > 0)

    Begin(self.explore)
    if HL.db.explorePins and HL.Explore and ns.EXPLORE and ns.EXPLORE.zones[mapID] then
        self:DrawExplore(mapID, w, h, scale)
    end
    Done(self.explore)

    Begin(self.lines)
    Begin(self.dots)
    if HL.shownActivity then
        local a = HL:FindActivity(HL.shownActivity)
        if a then self:DrawTrack(a, mapID, kids or HL:Descendants(mapID), w, h, scale) end
    end
    Done(self.lines)
    Done(self.dots)
end

-- Returns the number of dots drawn
function Pin:DrawHeat(sources, w, h, scale)
    if #sources == 0 then return 0 end
    -- bins a dot wide on screen, but no finer than the finest grid
    local finest = 1
    for _, s in ipairs(sources) do
        local sx = s.rect and (s.rect[2] - s.rect[1]) or 1
        finest = max(finest, s.grid.cols / sx)
    end
    local binsX = min(w * scale / max(2, HL.db.dotPx), finest)
    local binsY = binsX * h / w
    local bins, usedX = Grid.Bin(sources, binsX, binsY, HL.MAX_BINS)
    local top = Grid.Percentile(bins, HL.TOP_PERCENTILE)
    local size = w / usedX * HL.DOT_OVERLAP
    local alpha = HL.db.alpha / 100
    local palette = HL.db.palette
    for _, b in ipairs(bins) do
        local t = HL.HeatLevel(b[3], top)
        local r, g, bl = HL.PaletteColor(palette, t)
        local tex = Take(self.heat)
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", self, "TOPLEFT", b[1] * w, -b[2] * h)
        tex:SetSize(size, size)
        tex:SetVertexColor(r, g, bl, alpha * (0.45 + 0.55 * t))
    end
    return #bins
end

-- Areas of the zone's exploration challenge not discovered yet
function Pin:DrawExplore(mapID, w, h, scale)
    local E = HL.Explore
    local tour = E:Tour()
    local size = 18 / scale
    for _, e in ipairs((E:Zone(mapID))) do
        local a = e.a
        if not e.done and a.key then
            local b = Take(self.explore)
            b.mapID, b.area = mapID, a
            b:ClearAllPoints()
            b:SetPoint("CENTER", self, "TOPLEFT", a.x * w, -a.y * h)
            b:SetSize(size, size)
            b.core:SetSize(size * 0.72, size * 0.72)
            local target = tour and tour.target and tour.target.a == a
            b.core:SetVertexColor(HL.ACCENT[1], HL.ACCENT[2], HL.ACCENT[3], target and 1 or 0.85)
            pcall(b.mark.SetFont, b.mark, "Fonts\\FRIZQT__.TTF", math.max(6, 11 / scale), "OUTLINE")
        end
    end
end

function Pin:DrawTrack(a, mapID, kids, w, h, scale)
    local width = 3 / scale
    local r, g, b = HL.ACCENT[1], HL.ACCENT[2], HL.ACCENT[3]
    local first, lastX, lastY
    for _, seg in ipairs(a.segs or {}) do
        local rect
        if seg.map == mapID then
            rect = { 0, 1, 0, 1 }
        elseif kids[seg.map] then
            rect = HL:RectOn(seg.map, mapID)
        end
        if rect then
            local p = seg.p
            local sx, sy = rect[2] - rect[1], rect[4] - rect[3]
            local px, py
            for i = 1, #p - 1, 2 do
                local x = (rect[1] + p[i] * sx) * w
                local y = (rect[3] + p[i + 1] * sy) * h
                if px then
                    local line = Take(self.lines)
                    line:SetStartPoint("TOPLEFT", self, px, -py)
                    line:SetEndPoint("TOPLEFT", self, x, -y)
                    line:SetThickness(width)
                    line:SetVertexColor(r, g, b, 1)
                end
                px, py = x, y
                if not first then first = { x, y } end
                lastX, lastY = x, y
            end
        end
    end
    local size = 12 / scale
    if first then
        local d = Take(self.dots)
        d:ClearAllPoints()
        d:SetPoint("CENTER", self, "TOPLEFT", first[1], -first[2])
        d:SetSize(size, size)
        d:SetVertexColor(0.3, 1, 0.4, 1)
    end
    if lastX and not (HL.char.current and HL.char.current.id == a.id) then
        local d = Take(self.dots)
        d:ClearAllPoints()
        d:SetPoint("CENTER", self, "TOPLEFT", lastX, -lastY)
        d:SetSize(size, size)
        d:SetVertexColor(1, 0.2, 0.2, 1)
    end
end

---------------------------------------------------------------------------
-- Data provider
---------------------------------------------------------------------------
local Provider = CreateFromMixins and MapCanvasDataProviderMixin and CreateFromMixins(MapCanvasDataProviderMixin) or {}
HL.Provider = Provider

function Provider:OnAdded(map)
    MapCanvasDataProviderMixin.OnAdded(self, map)
    self.pin = map:AcquirePin("HeatlinePinTemplate")
end

function Provider:OnRemoved(map)
    map:RemoveAllPinsByTemplate("HeatlinePinTemplate")
    self.pin = nil
    MapCanvasDataProviderMixin.OnRemoved(self, map)
end

function Provider:RemoveAllData()
    if self.pin and self.pin.heat then self.pin:Clear() end
end

function Provider:RefreshAllData()
    if self.pin then self.pin:Draw() end
end

function Provider:OnMapChanged()
    self:RefreshAllData()
end

function HL:SetupWorldMap()
    if self.provider or not (WorldMapFrame and WorldMapFrame.AddDataProvider and MapCanvasDataProviderMixin) then return end
    self.provider = Provider
    WorldMapFrame:AddDataProvider(Provider)
    self:SetupMapButton()
    -- while the map is open, new heat shows every few seconds
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(3, function()
            if HL.dirty and WorldMapFrame:IsShown() then
                HL.dirty = false
                HL:RedrawMap()
            end
        end)
    end
end

function HL:RedrawMap()
    if self.provider and WorldMapFrame and WorldMapFrame:IsShown() then
        self.provider:RefreshAllData()
    end
    if self.mapButton then self:UpdateMapButton() end
end

-- Shows an activity's track on the world map (again: hides it)
function HL:ShowActivity(id)
    if self.shownActivity == id then
        self.shownActivity = nil
        self:Changed()
        return
    end
    local a = self:FindActivity(id)
    if not a then return end
    self.shownActivity = id
    local mapID = self:MainZone(a) or (a.segs[1] and a.segs[1].map)
    if mapID and not InCombatLockdown() then
        if OpenWorldMap then
            pcall(OpenWorldMap, mapID)
        elseif WorldMapFrame then
            ShowUIPanel(WorldMapFrame)
            WorldMapFrame:SetMapID(mapID)
        end
    end
    self:Changed()
end

---------------------------------------------------------------------------
-- The button on the world map: heatmap on/off, right-click opens the window
---------------------------------------------------------------------------
function HL:SetupMapButton()
    local parent = WorldMapFrame.ScrollContainer or WorldMapFrame
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(30, 30)
    b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 8, 8)
    b:SetFrameStrata("HIGH")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.07, 0.08, 0.85)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)
    icon:SetTexture("Interface\\AddOns\\Heatline\\media\\Logo")
    b.icon = icon
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            HL:ToggleWindow()
        else
            HL:SetHeat(not HL.db.heat)
        end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Heatline")
        GameTooltip:AddLine(L["Left-click: heatmap on/off"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: window"], 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.mapButton = b

    -- the filters, beside it: left-click next, right-click back
    local T = ns.Theme
    local function FilterButton(which, anchor)
        local fb = T.Button(parent, nil, 104, 22)
        fb:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
        fb:SetFrameStrata("HIGH")
        fb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        fb:SetScript("OnClick", function(_, button)
            HL:CycleFilter(which, button == "RightButton" and -1 or 1)
        end)
        local enter = fb:GetScript("OnEnter")
        fb:SetScript("OnEnter", function(self)
            enter(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(which == "range" and L["Time range"] or L["Way of travel"])
            GameTooltip:AddLine(L["Left-click: next, right-click: back"], 1, 1, 1)
            GameTooltip:Show()
        end)
        local leave = fb:GetScript("OnLeave")
        fb:SetScript("OnLeave", function(self) leave(self) GameTooltip:Hide() end)
        return fb
    end
    self.rangeButton = FilterButton("range", b)
    self.modeButton = FilterButton("mode", self.rangeButton)
    self:UpdateMapButton()
end

function HL:UpdateMapButton()
    local b = self.mapButton
    if not b then return end
    b.icon:SetDesaturated(not self.db.heat)
    b.icon:SetAlpha(self.db.heat and 1 or 0.5)
    local rb, mb = self.rangeButton, self.modeButton
    if rb then
        rb:SetLabel(self.RANGE_NAMES[self.db.filterRange])
        rb:SetPrimary(self.db.filterRange ~= "all")
        mb:SetLabel(self.FILTER_MODE_NAMES[self.db.filterMode])
        mb:SetPrimary(self.db.filterMode ~= "all")
        rb:SetShown(self.db.heat)
        mb:SetShown(self.db.heat)
    end
end
