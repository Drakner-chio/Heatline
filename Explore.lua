-- Heatline: Explore. Which areas of the exploration challenges you still
-- have to discover, and a guide to them one by one: through Shortest Path
-- Forever (arrow, tracker, flights) when it's installed, else the game's own
-- map waypoint. Areas and their map pieces: Explore_Data.lua (from the
-- client's tables, tools/gen_explore.py).
--
-- An area counts as discovered when the game has uncovered its map piece for
-- this character (C_MapExplorationInfo.GetExploredMapTextures) or the
-- challenge says so (for the two areas without a map piece).
local _, ns = ...
local HL = ns.HL
local L = ns.L

local sqrt, huge = math.sqrt, math.huge

local E = {}
ns.Explore = E
HL.Explore = E

E.OWNER = "Heatline"
E.TICK = 1                 -- seconds between checks while guiding
E.REACH = 30               -- yards: this close to an area's point ...
E.GIVE_UP = 10             -- ... for this many seconds without discovering it: skip it
E.TITLE_PREFIX = "Heatline: "

local function Data() return ns.EXPLORE end

---------------------------------------------------------------------------
-- What's discovered
---------------------------------------------------------------------------
function E:ExploredKeys(mapID)
    local keys = {}
    if not (C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures) then return keys end
    local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapID)
    if not ok or type(list) ~= "table" then return keys end
    for _, t in ipairs(list) do
        if HL.Num(t.offsetX) and HL.Num(t.offsetY) and HL.Num(t.textureWidth) and HL.Num(t.textureHeight) then
            keys[t.offsetX .. ":" .. t.offsetY .. ":" .. t.textureWidth .. ":" .. t.textureHeight] = true
        end
    end
    return keys
end

-- Done according to the challenge (criteria by ID)
function E:CriteriaDone(ach, crit)
    if GetAchievementCriteriaInfoByID then
        local ok, _, _, done = pcall(GetAchievementCriteriaInfoByID, ach, crit)
        if ok and done ~= nil then return done and true or false end
    end
    if GetAchievementNumCriteria and GetAchievementCriteriaInfo then
        local ok, n = pcall(GetAchievementNumCriteria, ach)
        if ok and HL.Num(n) then
            for i = 1, n do
                local r = { pcall(GetAchievementCriteriaInfo, ach, i) }
                if r[1] and r[11] == crit then return r[4] and true or false end
            end
        end
    end
    return false
end

function E:ChallengeDone(ach)
    if not GetAchievementInfo then return false end
    local ok, _, _, _, done = pcall(GetAchievementInfo, ach)
    return ok and done and true or false
end

-- An area's name in the game's language
function E:AreaName(a)
    if a.area and a.area > 0 and C_Map and C_Map.GetAreaInfo then
        local ok, name = pcall(C_Map.GetAreaInfo, a.area)
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return a.name
end

function E:ZoneName(mapID)
    return HL:MapName(mapID)
end

-- One zone: list of { a = area data, done = bool }, done count, total
function E:Zone(mapID, keys)
    local z = Data().zones[mapID]
    if not z then return {}, 0, 0 end
    keys = keys or self:ExploredKeys(mapID)
    local list, done = {}, 0
    for _, a in ipairs(z.areas) do
        local d = (a.key and keys[a.key]) or false
        if not d and not a.key then d = self:CriteriaDone(z.ach, a.crit) end
        list[#list + 1] = { a = a, done = d }
        if d then done = done + 1 end
    end
    return list, done, #z.areas
end

-- Zones of a continent (its challenge's order): list of { map, done, total, complete }
function E:Continent(cid)
    local c = Data().continents[cid]
    local byAch = {}
    for mapID, z in pairs(Data().zones) do byAch[z.ach] = mapID end
    local out, complete = {}, 0
    for _, ach in ipairs(c.achs) do
        local mapID = byAch[ach]
        if mapID then
            local _, done, total = self:Zone(mapID)
            local full = done >= total or self:ChallengeDone(ach)
            out[#out + 1] = { map = mapID, done = done, total = total, complete = full }
            if full then complete = complete + 1 end
        end
    end
    return out, complete, #out
end

-- The continent challenge the player's position belongs to
function E:ContinentOfMap(mapID)
    local z = Data().zones[mapID]
    local cmap = z and z.continent
    if not cmap and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(mapID)
        while info and info.mapType and info.mapType > 2 and info.parentMapID do
            info = C_Map.GetMapInfo(info.parentMapID)
        end
        cmap = info and info.mapID
    end
    for cid, c in pairs(Data().continents) do
        if c.map == cmap then return cid end
    end
end

---------------------------------------------------------------------------
-- Distances: zone points on their continent map, in yards
---------------------------------------------------------------------------
local function OnContinent(mapID, x, y, cmap)
    if mapID == cmap then return x, y end
    local r = HL:RectOn(mapID, cmap)
    if not r then return end
    return r[1] + x * (r[2] - r[1]), r[3] + y * (r[4] - r[3])
end

-- Where the player is on a continent map (x, y 0-1), or nil
local function PlayerOn(cmap)
    if not (C_Map and C_Map.GetPlayerMapPosition) then return end
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, cmap, "player")
    if not ok or type(pos) ~= "table" then return end
    local x, y = pos:GetXY()
    if HL.Num(x) and HL.Num(y) and (x > 0 or y > 0) then return x, y end
end

-- Yards from the player to an area (huge if it can't be worked out)
function E:Distance(mapID, a)
    local z = Data().zones[mapID]
    local cmap = z and z.continent
    if not cmap then return huge end
    local px, py = PlayerOn(cmap)
    local tx, ty = OnContinent(mapID, a.x, a.y, cmap)
    if not (px and tx) then return huge end
    local w, h = HL:MapYards(cmap)
    local dx, dy = (tx - px) * w, (ty - py) * h
    return sqrt(dx * dx + dy * dy)
end

---------------------------------------------------------------------------
-- The guide. tour = { scope = { zone = mapID } | { continent = cid },
--   target = { map, a }, skipped = { [key] = true }, near = time near the target,
--   via = "spf" | "waypoint" }
---------------------------------------------------------------------------
local tour

function E:Tour() return tour end

-- Shortest Path Forever's public API, if it's there and a version we know
function E:SPF()
    local spf = _G.ShortestPathForever
    local api = type(spf) == "table" and spf.API
    if type(api) ~= "table" or (api.version ~= 1 and api.version ~= 2) then return end
    if type(api.NavigateRoute) ~= "function" or type(api.Cancel) ~= "function"
        or type(api.CurrentStop) ~= "function" or type(api.Ended) ~= "function" then return end
    return api
end

-- The areas a tour may go to: list of { map, a }
function E:Candidates(scope)
    local maps = {}
    if scope.zone then
        maps[1] = scope.zone
    else
        for _, z in ipairs(self:Continent(scope.continent)) do
            if not z.complete then maps[#maps + 1] = z.map end
        end
    end
    local out = {}
    for _, mapID in ipairs(maps) do
        local list = self:Zone(mapID)
        for _, e in ipairs(list) do
            if not e.done and e.a.key and not (tour and tour.skipped[e.a.key]) then
                out[#out + 1] = { map = mapID, a = e.a }
            end
        end
    end
    return out
end

-- The nearest area still to discover
function E:Nearest(scope)
    local best, bd = nil, huge
    for _, c in ipairs(self:Candidates(scope)) do
        local d = self:Distance(c.map, c.a)
        if not best or d < bd then best, bd = c, d end
    end
    return best, bd
end

local function Left(mapID)
    local _, done, total = E:Zone(mapID)
    return total - done
end

-- Sends the player to an area. True when it worked.
function E:Send(target)
    local name, zone = self:AreaName(target.a), self:ZoneName(target.map)
    local api = self:SPF()
    if api then
        local ok, res = pcall(api.NavigateRoute, self.OWNER, { {
            map = target.map, x = target.a.x, y = target.a.y,
            title = self.TITLE_PREFIX .. name,
            tooltip = string.format(L["%s - %d left in the zone"], zone, Left(target.map)),
        } })
        if ok and res then tour.via = "spf" return true end
        return false
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(target.map) then return false end
        local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(target.map, target.a.x, target.a.y))
        if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
        if ok then tour.via = "waypoint" return true end
    end
    return false
end

local function ClearWaypoint()
    if tour and tour.via == "waypoint" and C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
    local api = E:SPF()
    if api and tour and tour.via == "spf" then
        local ok, cur = pcall(api.CurrentStop, E.OWNER)
        if ok and cur then pcall(api.Cancel, E.OWNER) end
    end
end

-- Picks the next area (nearest from here) and sends you there
function E:Next(quiet)
    if not tour then return end
    local target = self:Nearest(tour.scope)
    if not target then
        local scope = tour.scope
        self:Stop(true)
        HL:Print(scope.zone and string.format(L["%s: every area discovered!"], self:ZoneName(scope.zone))
            or L["Every area to go to is discovered!"])
        return
    end
    tour.target, tour.near, tour.pending = target, nil, nil
    if not self:Send(target) then tour.pending = true end
    if not quiet then
        HL:Print(string.format(L["Next: %s (%s)"], self:AreaName(target.a), self:ZoneName(target.map)))
    end
    HL:Changed()
end

-- scope: { zone = mapID } or { continent = cid }; first: an area to start with
function E:Start(scope, first)
    if tour then ClearWaypoint() end
    tour = { scope = scope, skipped = {} }
    if not self.ticker and C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(self.TICK, function() E:Tick() end)
    end
    if first then
        tour.target = first
        if not self:Send(first) then tour.pending = true end
        HL:Print(string.format(L["Next: %s (%s)"], self:AreaName(first.a), self:ZoneName(first.map)))
        HL:Changed()
    else
        self:Next()
    end
    if not tour then return end
    if not self:SPF() then
        HL:Print(L["Tip: with Shortest Path Forever installed, Heatline guides you with its arrow, across zones and with flights."])
    end
end

function E:Stop(quiet)
    if not tour then return end
    ClearWaypoint()
    tour = nil
    if not quiet then HL:Print(L["Exploring stopped."]) end
    HL:Changed()
end

function E:Skip()
    if not (tour and tour.target) then return end
    tour.skipped[tour.target.a.key] = true
    HL:Print(string.format(L["Skipped: %s"], self:AreaName(tour.target.a)))
    self:Next()
end

function E:Tick(now)
    if not tour then return end
    now = now or GetTime()
    local t = tour.target
    if not t then self:Next(true) return end
    -- discovered?
    if self:ExploredKeys(t.map)[t.a.key] then
        HL:Print(string.format(L["Discovered: %s - %d left in %s"], self:AreaName(t.a), Left(t.map), self:ZoneName(t.map)))
        self:Next(true)
        return
    end
    -- the guide was cancelled in Shortest Path (by hand, or another route)
    local api = self:SPF()
    if tour.via == "spf" and api then
        local ok, ended = pcall(api.Ended, self.OWNER)
        if ok and (ended == "cancelled" or ended == "cleared" or ended == "replaced") then
            self:Stop(true)
            HL:Print(L["Exploring stopped (the route was ended in Shortest Path)."])
            return
        end
    end
    if tour.pending then           -- refused before (combat): try again
        if self:Send(t) then tour.pending = nil end
    end
    -- there but nothing discovered: the point lies just outside what counts; move on
    if self:Distance(t.map, t.a) <= self.REACH then
        tour.near = tour.near or now
        if now - tour.near >= self.GIVE_UP then
            tour.skipped[t.a.key] = true
            HL:Print(string.format(L["%s wasn't discovered here - skipped for now."], self:AreaName(t.a)))
            self:Next(true)
        end
    else
        tour.near = nil
    end
    if HL.page == "explore" then HL:RefreshWindow() end
end

-- A short status line for the window
function E:Status()
    if not tour then return nil end
    local t = tour.target
    if not t then return L["Looking for the next area..."] end
    local d = self:Distance(t.map, t.a)
    local dist = d < huge and ("  -  " .. HL.Distance(d)) or ""
    return string.format("%s (%s)%s", self:AreaName(t.a), self:ZoneName(t.map), dist)
end

-- Slash: /heat explore [zone|stop|skip|kalimdor|ek]
function E:Slash(arg)
    arg = (arg or ""):lower()
    if arg == "stop" then return self:Stop() end
    if arg == "skip" then return self:Skip() end
    if arg == "kalimdor" or arg == "kal" then return self:Start({ continent = 62355 }) end
    if arg == "ek" or arg == "eastern" then return self:Start({ continent = 62353 }) end
    if arg == "" or arg == "zone" then
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        if mapID and Data().zones[mapID] then return self:Start({ zone = mapID }) end
        local cid = mapID and self:ContinentOfMap(mapID)
        if cid then return self:Start({ continent = cid }) end
        HL:Print(L["Nothing to explore here."])
        return
    end
    HL:Print(L["Explore: /heat explore (this zone), /heat explore kalimdor | ek, /heat explore skip | stop"])
end
