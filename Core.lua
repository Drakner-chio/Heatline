-- Heatline: settings, saved data, formatting, events and /heat.
local ADDON, ns = ...
local L = ns.L

local floor, abs, max = math.floor, math.abs, math.max

local HL = {}
ns.HL = HL
_G.Heatline = HL

HL.ACCENT = { 1, 0.416, 0.169 }   -- ff6a2b
HL.MAX_ACTIVITIES = 300
HL.dataVersion = 0   -- goes up with every change to the recorded data

-- Heatmap filters, in the order the buttons go through them
HL.RANGES = { "all", "30d", "7d", "today", "days", "picked" }
HL.RANGE_NAMES = { all = "All time", ["30d"] = "30 days", ["7d"] = "7 days", today = "Today",
    days = "Chosen days", picked = "Chosen activities" }
HL.FILTER_MODES = { "all", "foot", "mount", "swim", "fly" }
HL.FILTER_MODE_NAMES = { all = "All travel", foot = "On foot", mount = "Mounted", swim = "Swimming", fly = "Flying" }

local function IsIn(list, v)
    for _, x in ipairs(list) do if x == v then return true end end
end

-- Account-wide settings (HeatlineDB)
HL.DEFAULTS = {
    record = true,      -- record where you go
    taxi = false,       -- count flight paths
    idleMinutes = 10,   -- a break this long ends an activity
    autoActivities = true, -- activities start and end by themselves
    filterRange = "all",   -- heatmap: all, 30d, 7d, today
    filterMode = "all",    -- heatmap: all, foot, mount, swim, fly
    heat = true,        -- heatmap on the world map
    alpha = 85,         -- heatmap opacity, percent
    dim = 30,           -- darken the map under the heatmap, percent
    dotPx = 5,          -- size of a heat dot on screen, pixels
    palette = "ember",
    minimap = true,     -- minimap button
    minimapAngle = 215,
    upload = false,     -- show "Upload now" (for the Discord uploader)
    explorePins = true, -- areas still to discover on the zone map
}

-- Per-character data (HeatlineCharDB)
local function NewChar()
    return {
        maps = {},          -- [mapID] = heat grid (Grid.lua) with yards and seconds
        activities = {},    -- finished activities, newest first
        current = nil,      -- the activity under way
        total = { yards = 0, moving = 0, modes = {} },
        days = {},          -- ["2026-11-30"] = yards
        records = {},       -- yards / moving = { v = number, id = activity id, when = time }
        nextID = 1,
        pickDays = {},      -- ["2026-11-30"] = true: days chosen for the heatmap
    }
end
HL.NewChar = NewChar

local function Num(v)
    return type(v) == "number" and v == v and not (issecretvalue and issecretvalue(v))
end
HL.Num = Num

function HL:LoadSettings()
    if type(HeatlineDB) ~= "table" then HeatlineDB = {} end
    local db = HeatlineDB
    for k, v in pairs(self.DEFAULTS) do
        if type(db[k]) ~= type(v) then db[k] = v end
    end
    if not self.PALETTES or not self.PALETTES[db.palette] then db.palette = self.DEFAULTS.palette end
    if not IsIn(self.RANGES, db.filterRange) then db.filterRange = "all" end
    if not IsIn(self.FILTER_MODES, db.filterMode) then db.filterMode = "all" end
    self.db = db

    if type(HeatlineCharDB) ~= "table" then HeatlineCharDB = NewChar() end
    local c = HeatlineCharDB
    local fresh = NewChar()
    for k, v in pairs(fresh) do
        if type(c[k]) ~= type(v) then c[k] = v end
    end
    if type(c.current) ~= "table" then c.current = nil end
    if type(c.total.modes) ~= "table" then c.total.modes = {} end
    self.char = c
end

---------------------------------------------------------------------------
-- Maps
---------------------------------------------------------------------------
HL.mapYards = {}

-- Width and height of a map in yards (east-west, north-south). Maps the game
-- can't measure are taken as 1500 x 1000 (the third result is then true).
function HL:MapYards(mapID)
    local hit = self.mapYards[mapID]
    if hit then return hit[1], hit[2], hit[3] end
    local w, h
    if C_Map and C_Map.GetMapWorldSize then
        local ok, a, b = pcall(C_Map.GetMapWorldSize, mapID)
        if ok and Num(a) and Num(b) and a > 0 and b > 0 then w, h = a, b end
    end
    if not w and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok1, _, p1 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(0, 0))
        local ok2, _, p2 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(1, 1))
        if ok1 and ok2 and p1 and p2 then
            local ax, ay = p1:GetXY()
            local bx, by = p2:GetXY()
            if Num(ax) and Num(ay) and Num(bx) and Num(by) then
                -- the world's x runs north, y west
                local ww, hh = abs(ay - by), abs(ax - bx)
                if ww > 1 and hh > 1 then w, h = ww, hh end
            end
        end
    end
    local guess = not w
    if guess then w, h = 1500, 1000 end
    self.mapYards[mapID] = { w, h, guess }
    return w, h, guess
end

function HL:MapName(mapID)
    if mapID and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(mapID)
        if info and info.name and info.name ~= "" then return info.name end
    end
    return L["Unknown zone"]
end

-- The heat grid of a map, made on first use
function HL:MapEntry(mapID)
    local maps = self.char.maps
    local e = maps[mapID]
    if not e then
        e = ns.Grid.New(self:MapYards(mapID))
        maps[mapID] = e
    end
    return e
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
local function German()
    return (ns.locale or (GetLocale and GetLocale())) == "deDE"
end

local function Decimal(fmt, v)
    local s = string.format(fmt, v)
    if German() then s = s:gsub("%.", ",") end
    return s
end

-- Yards as km / m
function HL.Distance(yards)
    local m = (yards or 0) * 0.9144
    if m >= 100000 then return Decimal("%.0f km", m / 1000) end
    if m >= 1000 then return Decimal("%.1f km", m / 1000) end
    return string.format("%d m", floor(m + 0.5))
end

function HL.Duration(sec)
    sec = floor((sec or 0) + 0.5)
    if sec < 60 then return string.format("%d s", sec) end
    local m = floor(sec / 60)
    if m < 60 then return string.format("%d min", m) end
    return string.format("%d h %02d min", floor(m / 60), m % 60)
end

function HL.Percent(f)
    f = (f or 0) * 100
    if f > 0 and f < 0.1 then return German() and "<0,1 %" or "<0.1%" end
    return Decimal(German() and "%.1f %%" or "%.1f%%", f)
end

function HL.DateText(t)
    if German() then return date("%d.%m.%Y  %H:%M", t) end
    return date("%Y-%m-%d  %H:%M", t)
end

function HL.DayKey(t)
    return date("%Y-%m-%d", t)
end

---------------------------------------------------------------------------
-- Activity names: time of day, walk or ride, main zone
---------------------------------------------------------------------------
local PARTS = {
    { 5, "Morning" }, { 11, "Midday" }, { 14, "Afternoon" }, { 18, "Evening" }, { 22, "Night" },
}

function HL:MainZone(a)
    local best, by = nil, -1
    for mapID, y in pairs(a.zones or {}) do
        if y > by then best, by = mapID, y end
    end
    return best
end

function HL:AutoName(a)
    local hour = tonumber(date("%H", a.start or 0)) or 12
    local part = "Night"
    for _, p in ipairs(PARTS) do
        if hour >= p[1] then part = p[2] end
    end
    if hour < 5 then part = "Night" end
    local m = a.modes or {}
    local ride = (m.mount or 0) + (m.fly or 0) + (m.taxi or 0) > (m.foot or 0) + (m.swim or 0)
    local kind = L[part .. (ride and " ride" or " walk")]
    return string.format(L["%s in %s"], kind, self:MapName(self:MainZone(a)))
end

function HL:ActivityName(a)
    if type(a.name) == "string" and a.name ~= "" then return a.name end
    return self:AutoName(a)
end

function HL:FindActivity(id)
    local c = self.char
    if c.current and c.current.id == id then return c.current end
    for i, a in ipairs(c.activities) do
        if a.id == id then return a, i end
    end
end

function HL:RenameActivity(id, name)
    local a = self:FindActivity(id)
    if not a then return end
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    a.name = name ~= "" and name:sub(1, 60) or nil
    self:Changed()
end

function HL:DeleteActivity(id)
    local a, i = self:FindActivity(id)
    if not i then return end
    table.remove(self.char.activities, i)
    if self.shownActivity == id then self.shownActivity = nil end
    for _, r in pairs(self.char.records) do
        if r.id == id then r.id = nil end   -- the record stays, the link goes
    end
    self:Changed()
end

---------------------------------------------------------------------------
-- Clearing
---------------------------------------------------------------------------
function HL:ClearZone(mapID)
    self.char.maps[mapID] = nil
    if self.Recorder then self.Recorder:Break() end
    self:Print(string.format(L["Cleared %s."], self:MapName(mapID)))
    self:Changed()
end

function HL:ClearAll()
    local info = self.char and self.char.info
    local share = self.char and self.char.share
    HeatlineCharDB = NewChar()
    self.char = HeatlineCharDB
    self.char.info = info
    self.char.share = share
    self.shownActivity = nil
    if self.Recorder then self.Recorder:Reset() end
    self:Print(L["Everything cleared."])
    self:Changed()
end

---------------------------------------------------------------------------
-- Changes: redraw what's open
---------------------------------------------------------------------------
function HL:Changed()
    self.dataVersion = self.dataVersion + 1
    if self.RedrawMap then self:RedrawMap() end
    if self.RefreshWindow then self:RefreshWindow() end
    if self.UpdateMinimapButton then self:UpdateMinimapButton() end
end

function HL:Print(msg)
    print("|cffff6a2bHeatline|r: " .. tostring(msg))
end

function HL:SetRecording(on)
    self.db.record = on and true or false
    if not on and self.Recorder then self.Recorder:Break() end
    self:Print(on and L["Recording on."] or L["Recording off."])
    self:Changed()
end

-- Heatmap filters: step = 1 next, -1 previous
function HL:CycleFilter(which, step)
    local list = which == "range" and self.RANGES or self.FILTER_MODES
    local key = which == "range" and "filterRange" or "filterMode"
    local i = 1
    for n, v in ipairs(list) do if v == self.db[key] then i = n end end
    i = (i - 1 + (step or 1)) % #list + 1
    self.db[key] = list[i]
    self:Changed()
end

---------------------------------------------------------------------------
-- Choosing days and activities for the heatmap
---------------------------------------------------------------------------

-- Every day key from day key `a` to `b` (either order), at most 400
function HL.DayRange(a, b)
    local function T(key)
        local y, m, d = key:match("^(%d+)-(%d+)-(%d+)$")
        return time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    end
    local ta, tb = T(a), T(b)
    if ta > tb then ta, tb = tb, ta end
    local out = {}
    local t = ta
    while t <= tb + 3600 and #out < 400 do
        out[#out + 1] = HL.DayKey(t)
        t = t + 86400
    end
    return out
end

-- Clicking a day: chooses or unchooses it; with `range` every day from the
-- day clicked before. Switches the heatmap to the chosen days.
function HL:PickDay(key, range)
    local days = self.char.pickDays
    if range and self.dayAnchor then
        for _, k in ipairs(HL.DayRange(self.dayAnchor, key)) do days[k] = true end
    else
        days[key] = not days[key] or nil
    end
    self.dayAnchor = key
    self.db.filterRange = "days"
    self:Changed()
end

-- Chooses exactly these days (list of day keys); nil or {} clears
function HL:PickDays(list)
    local days = {}
    for _, k in ipairs(list or {}) do days[k] = true end
    self.char.pickDays = days
    self.dayAnchor = nil
    if list and #list > 0 then self.db.filterRange = "days" end
    self:Changed()
end

function HL:PickedDayCount()
    local n, yards = 0, 0
    for k in pairs(self.char.pickDays) do
        n = n + 1
        yards = yards + (self.char.days[k] or 0)
    end
    return n, yards
end

-- An activity on the heatmap or not; choosing one switches the heatmap to
-- the chosen activities
function HL:PickActivity(id)
    local a = self:FindActivity(id)
    if not a then return end
    a.pick = not a.pick or nil
    if a.pick then self.db.filterRange = "picked" end
    self:Changed()
end

-- Is the activity in the time range set?
function HL:ActivityInRange(a, range, from)
    if range == "picked" then return a.pick and true or false end
    if range == "days" then
        local days = self.char.pickDays
        for _, k in ipairs(HL.DayRange(HL.DayKey(a.start or 0), HL.DayKey(a.stop or a.start or 0))) do
            if days[k] then return true end
        end
        return false
    end
    return (a.stop or a.start or 0) >= (from or 0)
end

function HL:SetFilter(which, value)
    self.db[which == "range" and "filterRange" or "filterMode"] = value
    self:Changed()
end

-- The Discord uploader reads Heatline's saved file, which the game only
-- writes on logout or /reload: "Upload now" reloads the interface.
function HL:UploadNow()
    if InCombatLockdown and InCombatLockdown() then
        self:Print(L["Not in combat."])
        return
    end
    if ReloadUI then ReloadUI() end
end

-- Activities by hand (key bindings and /heat)
function HL:StartStop()
    if self.char.current then self.Recorder:StopActivity() else self.Recorder:StartActivity() end
end

function HL:TogglePause()
    if not self.char.current then
        self:Print(L["No activity under way."])
        return
    end
    self.Recorder:TogglePause()
end

function HL:SetHeat(on)
    self.db.heat = on and true or false
    self:Print(on and L["Heatmap on."] or L["Heatmap off."])
    self:Changed()
end

---------------------------------------------------------------------------
-- /heat
---------------------------------------------------------------------------
function HL:Slash(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "" then
        if self.ToggleWindow then self:ToggleWindow() end
    elseif msg == "rec" or msg == "record" then
        self:SetRecording(not self.db.record)
    elseif msg == "map" or msg == "heat" then
        self:SetHeat(not self.db.heat)
    elseif msg == "start" then
        self.Recorder:StartActivity()
    elseif msg == "stop" then
        if self.char.current then self.Recorder:StopActivity() else self:Print(L["No activity under way."]) end
    elseif msg:match("^explore") then
        if self.Explore then self.Explore:Slash(msg:match("^explore%s*(.*)$")) end
    elseif msg == "upload" then
        self:UploadNow()
    elseif msg == "pause" then
        self:TogglePause()
    elseif msg == "stats" then
        local t = self.char.total
        self:Print(string.format(L["%s in total, %s moving, %d activities."],
            HL.Distance(t.yards), HL.Duration(t.moving), #self.char.activities))
    else
        self:Print(L["Commands: /heat (window), /heat start, /heat stop, /heat pause, /heat explore, /heat rec (recording on/off), /heat map (heatmap on/off), /heat stats"])
    end
end

-- Key bindings (Bindings.xml)
BINDING_HEADER_HEATLINE = "Heatline"
BINDING_NAME_HEATLINE_STARTSTOP = L["Start / stop activity"]
BINDING_NAME_HEATLINE_PAUSE = L["Pause / carry on activity"]
BINDING_NAME_HEATLINE_HEAT = L["Heatmap on/off"]
BINDING_NAME_HEATLINE_WINDOW = L["Open the window"]

SLASH_HEATLINE1 = "/heat"
SLASH_HEATLINE2 = "/heatline"
SlashCmdList.HEATLINE = function(msg) HL:Slash(msg) end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
HL.events = events
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" and arg == ADDON then
        HL:LoadSettings()
    elseif event == "PLAYER_LOGIN" then
        if not HL.db then HL:LoadSettings() end
        local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
        local v = meta and meta(ADDON, "Version")
        HL.version = (v and not v:find("@")) and v or "dev"
        HL.char.info = { name = UnitName and UnitName("player"), realm = GetRealmName and GetRealmName(),
            class = UnitClass and select(2, UnitClass("player")) }
        if HL.Recorder then HL.Recorder:Start() end
        if HL.SetupWorldMap then HL:SetupWorldMap() end
        if HL.SetupMinimapButton then HL:SetupMinimapButton() end
    elseif event == "PLAYER_LOGOUT" then
        if HL.Recorder then HL.Recorder:Logout() end
        if HL.WriteForeverline then HL:WriteForeverline() end
    end
end)
