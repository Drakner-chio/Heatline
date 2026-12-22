-- A small fake of the game's API: enough to load Heatline outside the game
-- and drive it. Frames take any method; the ones the tests look at remember
-- what they were given.

LOG = {}
REAL_PRINT = print
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    LOG[#LOG + 1] = table.concat(t, " ")
end

local Methods = {}
local MT = {
    __index = function(obj, k)
        if Methods[k] then return Methods[k] end
        if type(k) == "string" and k:sub(1, 2) == "__" then return nil end
        return function() end
    end,
}

ALL = {}
local function New(kind, name, parent)
    local o = setmetatable({ __kind = kind, __parent = parent, __scripts = {}, __shown = true,
        __text = "", __w = 100, __h = 20, __points = {} }, MT)
    if name then _G[name] = o end
    ALL[#ALL + 1] = o
    return o
end
NewObj = New

function Methods:CreateTexture() return New("Texture", nil, self) end
function Methods:CreateFontString() return New("FontString", nil, self) end
function Methods:CreateLine() return New("Line", nil, self) end
function Methods:Show()
    local was = self.__shown
    self.__shown = true
    if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end
end
function Methods:Hide()
    local was = self.__shown
    self.__shown = false
    if was and self.__scripts.OnHide then self.__scripts.OnHide(self) end
end
function Methods:SetShown(v) if v then self:Show() else self:Hide() end end
function Methods:IsShown() return self.__shown end
function Methods:SetScript(k, fn) self.__scripts[k] = fn end
function Methods:GetScript(k) return self.__scripts[k] end
function Methods:SetText(t) self.__text = t == nil and "" or tostring(t) end
function Methods:GetText() return self.__text end
function Methods:SetSize(w, h) self.__w, self.__h = w, h end
function Methods:SetWidth(w) self.__w = w end
function Methods:SetHeight(h) self.__h = h end
function Methods:GetWidth() return self.__w end
function Methods:GetHeight() return self.__h end
function Methods:SetPoint(...) self.__points[#self.__points + 1] = { ... } end
function Methods:ClearAllPoints() self.__points = {} end
function Methods:SetVertexColor(r, g, b, a) self.__color = { r, g, b, a } end
function Methods:SetAlpha(a) self.__alpha = a end
function Methods:SetStartPoint(...) self.__start = { ... } end
function Methods:SetEndPoint(...) self.__end = { ... } end
function Methods:Click(button)
    if self.__scripts.OnClick then self.__scripts.OnClick(self, button or "LeftButton") end
end
-- sliders and scroll frames
function Methods:SetMinMaxValues(lo, hi) self.__lo, self.__hi = lo, hi end
function Methods:SetValue(v)
    self.__value = v
    if self.__scripts.OnValueChanged then self.__scripts.OnValueChanged(self, v) end
end
function Methods:GetValue() return self.__value end
function Methods:GetVerticalScroll() return self.__scroll or 0 end
function Methods:SetVerticalScroll(v) self.__scroll = v end

function CreateFrame(kind, name, parent, template)
    local f = New(kind, name, parent)
    return f
end

UIParent = New("Frame", "UIParent")
Minimap = New("Frame", "Minimap")
function Minimap:GetCenter() return 100, 100 end
GameTooltip = New("Frame", "GameTooltip")
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
POPUPS = {}
function StaticPopup_Show(which, text) POPUPS[#POPUPS + 1] = { which = which, text = text } end
function InCombatLockdown() return false end
function GetCursorPosition() return 0, 0 end
function ShowUIPanel(f) f:Show() end

-- Time: the tests set NOW (GetTime) and CLOCK (time())
NOW, CLOCK = 1000, 1764500000   -- 2025-11-30 around 11:53 UTC
function GetTime() return NOW end
time = function(t) if t then return os.time(t) end return CLOCK end
date = os.date
LOCALE = "enUS"
function GetLocale() return LOCALE end

-- Timers: tickers are kept, the tests run them by hand
TICKERS = {}
C_Timer = {
    NewTicker = function(sec, fn) local t = { sec = sec, fn = fn } TICKERS[#TICKERS + 1] = t return t end,
    After = function(sec, fn) fn() end,
}

-- The player: the tests move POS around
POS = { map = 1, x = 0.5, y = 0.5 }
PLAYER = { taxi = false, mounted = false, swimming = false, flying = false }
function UnitOnTaxi() return PLAYER.taxi end
function IsMounted() return PLAYER.mounted end
function IsSwimming() return PLAYER.swimming end
function IsFlying() return PLAYER.flying end

local function Vec(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
CreateVector2D = Vec

-- Maps: 1 = Testland (2000 x 1000 yards), 2 = Otherland (1000 x 1000),
-- 10 = a continent holding 1 at its left half
MAPS = {
    [1] = { name = "Testland", w = 2000, h = 1000, parent = 10 },
    [2] = { name = "Otherland", w = 1000, h = 1000 },
    [10] = { name = "Continent", w = 8000, h = 4000 },
}
C_Map = {
    GetBestMapForUnit = function() return POS.map end,
    GetPlayerMapPosition = function(mapID)
        if POS.map ~= mapID or POS.x == nil then return nil end
        return Vec(POS.x, POS.y)
    end,
    GetMapWorldSize = function(mapID)
        local m = MAPS[mapID]
        if m then return m.w, m.h end
        return 0, 0
    end,
    GetMapInfo = function(mapID)
        local m = MAPS[mapID]
        return m and { mapID = mapID, name = m.name } or nil
    end,
    GetMapChildrenInfo = function(mapID)
        local out = {}
        for id, m in pairs(MAPS) do
            if m.parent == mapID then out[#out + 1] = { mapID = id, name = m.name } end
        end
        return out
    end,
    GetMapRectOnMap = function(child, parent)
        if child == 1 and parent == 10 then return 0, 0.5, 0.25, 0.75 end
        return 0, 0, 0, 0
    end,
}
C_AddOns = { GetAddOnMetadata = function() return "1.0.0-test" end }

-- The world map: a data provider gets a fake canvas
function CreateFromMixins(...)
    local o = {}
    for i = 1, select("#", ...) do
        for k, v in pairs((select(i, ...))) do o[k] = v end
    end
    return o
end
MapCanvasDataProviderMixin = {
    OnAdded = function(self, map) self.map = map end,
    OnRemoved = function() end,
}
MapCanvasPinMixin = {}

WorldMapFrame = New("Frame", "WorldMapFrame")
WorldMapFrame.ScrollContainer = New("Frame", nil, WorldMapFrame)
WorldMapFrame.__mapID = 1
WorldMapFrame.__scale = 1
function WorldMapFrame:GetMapID() return self.__mapID end
function WorldMapFrame:SetMapID(id) self.__mapID = id end
function WorldMapFrame:DenormalizeHorizontalSize(v) return 1000 * v end
function WorldMapFrame:DenormalizeVerticalSize(v) return 667 * v end
function WorldMapFrame:GetCanvasScale() return self.__scale end
function WorldMapFrame:AcquirePin(template)
    local pin = New("Frame", nil, self)
    for k, v in pairs(_G.HeatlinePinMixin) do pin[k] = v end
    pin.GetMap = function() return self end
    pin:OnLoad()
    pin:OnAcquired()
    return pin
end
function WorldMapFrame:AddDataProvider(p) self.provider = p p:OnAdded(self) end
function OpenWorldMap(mapID) WorldMapFrame:Show() WorldMapFrame:SetMapID(mapID) end

-- The addon's files run in this environment: reads go to the real globals,
-- and every global they assign is noted in GLOBAL_WRITES (taint check)
GLOBAL_WRITES = {}
ADDON_ENV = setmetatable({}, {
    __index = _G,
    __newindex = function(_, k, v)
        GLOBAL_WRITES[k] = true
        _G[k] = v
    end,
})

-- Loads the addon's files in TOC order with (name, namespace)
function LoadAddon()
    NS = {}
    local files = {}
    for line in io.lines("Heatline.toc") do
        if line:match("%.lua$") then files[#files + 1] = line end
    end
    for _, f in ipairs(files) do
        local chunk = assert(loadfile(f))
        setfenv(chunk, ADDON_ENV)
        chunk("Heatline", NS)
    end
    return NS
end

-- Fires an event at Heatline's event frame
function Fire(event, ...)
    local f = NS.HL.events
    f.__scripts.OnEvent(f, event, ...)
end

-- The player and reloading
function UnitName() return "Tankenstein" end
function GetRealmName() return "Forever" end
function UnitClass() return "Krieger", "WARRIOR", 1 end
RELOADS = 0
function ReloadUI() RELOADS = RELOADS + 1 end

-- Explore: real zones of the data, with where they lie on their continent
MAPS[1414] = { name = "Kalimdor", w = 12000, h = 8000 }
MAPS[1415] = { name = "Östliche Königreiche", w = 12000, h = 8000 }
MAPS[1440] = { name = "Ashenvale", w = 5800, h = 3870, parent = 1414, rect = { 0.40, 0.60, 0.30, 0.43 } }
MAPS[1411] = { name = "Durotar", w = 5290, h = 3525, parent = 1414, rect = { 0.60, 0.68, 0.45, 0.60 } }
MAPS[1420] = { name = "Tirisfal", w = 4500, h = 3000, parent = 1415, rect = { 0.40, 0.55, 0.10, 0.20 } }
local rectOn = C_Map.GetMapRectOnMap
C_Map.GetMapRectOnMap = function(child, parent)
    local m = MAPS[child]
    if m and m.rect and m.parent == parent then return m.rect[1], m.rect[2], m.rect[3], m.rect[4] end
    return rectOn(child, parent)
end
local playerPos = C_Map.GetPlayerMapPosition
C_Map.GetPlayerMapPosition = function(mapID)
    local m = MAPS[POS.map]
    if POS.x and m and m.parent == mapID and m.rect then
        local r = m.rect
        return Vec(r[1] + POS.x * (r[2] - r[1]), r[3] + POS.y * (r[4] - r[3]))
    end
    return playerPos(mapID)
end
C_Map.GetAreaInfo = function(area) return AREA_NAMES and AREA_NAMES[area] end

-- uncovered map pieces per map: EXPLORED[mapID] = { ["ox:oy:w:h"] = true }
EXPLORED = {}
C_MapExplorationInfo = {
    GetExploredMapTextures = function(mapID)
        local out = {}
        for key in pairs(EXPLORED[mapID] or {}) do
            local ox, oy, w, h = key:match("(%d+):(%d+):(%d+):(%d+)")
            out[#out + 1] = { offsetX = tonumber(ox), offsetY = tonumber(oy), textureWidth = tonumber(w),
                textureHeight = tonumber(h), fileDataIDs = { 1 } }
        end
        return out
    end,
}
ACH_DONE, CRIT_DONE = {}, {}
function GetAchievementInfo(id) return id, "Ach " .. id, 0, ACH_DONE[id] or false end
function GetAchievementCriteriaInfoByID(ach, crit) return "Crit " .. crit, 43, CRIT_DONE[crit] or false end

-- the game's map waypoint
WAYPOINT, SUPERTRACK = nil, false
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, x = x, y = y } end }
C_Map.CanSetUserWaypointOnMap = function() return true end
C_Map.SetUserWaypoint = function(p) WAYPOINT = p end
C_Map.ClearUserWaypoint = function() WAYPOINT = nil end
C_SuperTrack = { SetSuperTrackedUserWaypoint = function(on) SUPERTRACK = on end }

-- a stand-in for Shortest Path Forever's API (installed when a test sets SPF_ON)
SPF = { routes = {}, ended = nil, refuse = false }
function InstallSPF()
    ShortestPathForever = { API = {
        version = 2,
        NavigateRoute = function(owner, stops)
            if SPF.refuse then return false end
            SPF.routes[#SPF.routes + 1] = { owner = owner, stops = stops }
            SPF.current, SPF.ended = 1, nil
            return true
        end,
        CurrentStop = function() return SPF.current end,
        Ended = function() return SPF.ended end,
        Cancel = function() SPF.current, SPF.cancelled = nil, true end,
    } }
end
