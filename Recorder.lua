-- Heatline: recording. Once a second it reads where you are; when you've
-- moved, the way since the last reading goes into the heat grid of that map,
-- the statistics and the activity under way.
local _, ns = ...
local HL = ns.HL
local Grid = ns.Grid
local Num = HL.Num
local L = ns.L

local sqrt, max, min, floor = math.sqrt, math.max, math.min, math.floor

local R = {}
ns.Recorder = R
HL.Recorder = R

R.INTERVAL = 1        -- seconds between readings
R.MOVE_MIN = 0.8      -- yards; less between two readings is standing still
R.MAX_SPEED = 80      -- yards/s; faster is a port, hearthstone, death or loading screen
R.JUMP_MIN = 60       -- yards; jumps shorter than this always count as moving
R.TRACK_YARDS = 12    -- an activity's track keeps a point every this many yards
R.MIN_ACTIVITY = 50   -- yards; shorter activities are dropped

local function Round(v) return floor(v * 10000 + 0.5) / 10000 end

-- Where you are: map, x, y (0-1), or nothing (instances, loading screens,
-- secret values)
function R:Position()
    if not (C_Map and C_Map.GetBestMapForUnit) then return end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not Num(mapID) then return end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not ok2 or type(pos) ~= "table" then return end
    local ok3, x, y = pcall(pos.GetXY, pos)
    if not ok3 or not Num(x) or not Num(y) then return end
    if x < 0 or x > 1 or y < 0 or y > 1 or (x == 0 and y == 0) then return end
    return mapID, x, y
end

function R:Mode()
    if UnitOnTaxi and UnitOnTaxi("player") then return "taxi" end
    if IsSwimming and IsSwimming() then return "swim" end
    if IsFlying and IsFlying() then return "fly" end
    if IsMounted and IsMounted() then return "mount" end
    return "foot"
end

function R:Start()
    self:Reset()
    -- an activity from last time that has been idle for long enough is over
    self:CheckIdle(time())
    if C_Timer and C_Timer.NewTicker and not self.ticker then
        self.ticker = C_Timer.NewTicker(self.INTERVAL, function() R:Tick() end)
    end
end

function R:Reset()
    self.last = nil
    self.cells = {}
    self.modeCells = {}
    self.newSeg = true
end

-- Loses the thread: the next reading starts afresh (no line across a port)
function R:Break()
    self:CloseSegment()
    self.last = nil
    self.cells = {}
    self.modeCells = {}
    self.newSeg = true
end

function R:Logout()
    self:CloseSegment()
end

function R:Tick(now, clock)
    now = now or GetTime()
    clock = clock or time()
    local db = HL.db
    if not db then return end
    self:CheckIdle(clock)
    if not db.record then self.last = nil return end
    local mapID, x, y = self:Position()
    if not mapID then self:Break() return end
    local mode = self:Mode()
    if mode == "taxi" and not db.taxi then self:Break() return end

    local last = self.last
    if not last or last.map ~= mapID then
        self:Break()
        self.last = { map = mapID, x = x, y = y, t = now }
        return
    end
    local w, h = HL:MapYards(mapID)
    local dx, dy = (x - last.x) * w, (y - last.y) * h
    local d = sqrt(dx * dx + dy * dy)
    local dt = now - last.t
    if d < self.MOVE_MIN then
        last.t = now
        return
    end
    -- too far for the time between readings: a port. Readings come every
    -- second, so a long gap (loading screen) doesn't make a long jump count.
    if d > max(self.JUMP_MIN, min(dt, self.INTERVAL * 3) * self.MAX_SPEED) then
        self:Break()
        self.last = { map = mapID, x = x, y = y, t = now }
        return
    end
    self:Moved(mapID, last.x, last.y, x, y, d, min(dt, self.INTERVAL * 3), mode, clock)
    self.last = { map = mapID, x = x, y = y, t = now }
end

-- Counts the way from (x1, y1) to (x2, y2) on mapID: d yards in dt seconds
function R:Moved(mapID, x1, y1, x2, y2, d, dt, mode, clock)
    local c = HL.char
    local e = HL:MapEntry(mapID)
    if mode ~= "taxi" then
        self.cells[mapID] = Grid.Mark(e, x1, y1, x2, y2, self.cells[mapID])
        -- the same once more per way of travel, for the heatmap filter
        local mg = Grid.ModeGrid(e, mode)
        local key = mapID .. mode
        self.modeCells[key] = Grid.Mark(mg, x1, y1, x2, y2, self.modeCells[key])
    end
    e.yards = e.yards + d
    e.seconds = e.seconds + dt

    local t = c.total
    t.yards = t.yards + d
    t.moving = t.moving + dt
    t.modes[mode] = (t.modes[mode] or 0) + d
    local day = HL.DayKey(clock)
    c.days[day] = (c.days[day] or 0) + d

    local a = self:Activity(clock)
    if a and not a.paused then
        a.yards = a.yards + d
        a.moving = a.moving + dt
        a.modes[mode] = (a.modes[mode] or 0) + d
        a.zones[mapID] = (a.zones[mapID] or 0) + d
        a.stop = clock
        a.lastMove = clock
        self:Track(a, mapID, x1, y1, x2, y2, mode)
    end
    HL.dirty = true
    HL.dataVersion = (HL.dataVersion or 0) + 1
end

local function NewActivity(c, clock)
    local a = { id = c.nextID, start = clock, stop = clock, lastMove = clock, yards = 0, moving = 0,
        modes = {}, zones = {}, segs = {} }
    c.nextID = c.nextID + 1
    c.current = a
    return a
end

-- The activity under way; a new one when activities start by themselves
function R:Activity(clock)
    local c = HL.char
    local a = c.current
    if not a and HL.db.autoActivities then
        a = NewActivity(c, clock)
        self.newSeg = true
    end
    return a
end

---------------------------------------------------------------------------
-- By hand: start, stop, pause
---------------------------------------------------------------------------

-- Starts a new activity now (ends the one under way first). Activities
-- started by hand only end by hand.
function R:StartActivity(clock)
    local c = HL.char
    if c.current then self:Finish() end
    local a = NewActivity(c, clock or time())
    a.manual = true
    self.newSeg = true
    HL:Print(L["Activity started."])
    HL:Changed()
    return a
end

-- Ends the activity under way; true if it was kept
function R:StopActivity()
    local a = HL.char.current
    if not a then return false end
    local name = HL:ActivityName(a)
    local kept = self:Finish()
    if kept then
        HL:Print(string.format(L["Activity saved: %s, %s."], name, HL.Distance(a.yards)))
    else
        HL:Print(L["Activity too short, not saved."])
    end
    return kept
end

-- Pauses the activity under way or carries it on. While paused, the
-- activity takes in nothing (the heatmap and statistics go on) and doesn't
-- end by itself.
function R:TogglePause(clock)
    local a = HL.char.current
    if not a then return end
    clock = clock or time()
    if a.paused then
        a.paused = nil
        a.lastMove = clock
        self.newSeg = true
        HL:Print(L["Activity carries on."])
    else
        self:CloseSegment()
        a.paused = true
        HL:Print(L["Activity paused."])
    end
    HL:Changed()
end

-- An activity's track: segments { map = mapID, mode = way of travel,
-- p = { x1, y1, x2, y2, ... } } with a point every TRACK_YARDS; a new
-- segment on a new map or way of travel. `tail` is the newest position not
-- kept yet.
function R:Track(a, mapID, x1, y1, x2, y2, mode)
    local seg = a.segs[#a.segs]
    if self.newSeg or not seg or seg.map ~= mapID or seg.mode ~= mode then
        seg = { map = mapID, mode = mode, p = { Round(x1), Round(y1) } }
        a.segs[#a.segs + 1] = seg
        self.newSeg = false
    end
    local p = seg.p
    local w, h = HL:MapYards(mapID)
    local lx, ly = p[#p - 1], p[#p]
    local dx, dy = (x2 - lx) * w, (y2 - ly) * h
    if dx * dx + dy * dy >= self.TRACK_YARDS * self.TRACK_YARDS then
        p[#p + 1], p[#p + 2] = Round(x2), Round(y2)
        self.tail = nil
    else
        self.tail = { seg = seg, x = Round(x2), y = Round(y2) }
    end
end

-- Keeps the newest position at the end of the track
function R:CloseSegment()
    local tail = self.tail
    if tail then
        local p = tail.seg.p
        if p[#p - 1] ~= tail.x or p[#p] ~= tail.y then
            p[#p + 1], p[#p + 2] = tail.x, tail.y
        end
        self.tail = nil
    end
end

-- Ends the activity under way after a long enough break (not one started by
-- hand, not a paused one)
function R:CheckIdle(clock)
    local a = HL.char and HL.char.current
    if a and not a.manual and not a.paused
        and clock - (a.lastMove or a.stop or clock) > HL.db.idleMinutes * 60 then
        self:Finish()
    end
end

-- What the Discord uploader needs and can't look up outside the game: zone
-- names in the game's language, map sizes in yards (for the route picture)
-- and the automatic name
function R:AddShareInfo(a)
    local names, sizes = {}, {}
    local function Add(mapID)
        if mapID and not names[mapID] then
            names[mapID] = HL:MapName(mapID)
            local w, h = HL:MapYards(mapID)
            sizes[mapID] = { floor(w + 0.5), floor(h + 0.5) }
        end
    end
    for mapID in pairs(a.zones or {}) do Add(mapID) end
    for _, seg in ipairs(a.segs or {}) do Add(seg.map) end
    a.share = { names = names, sizes = sizes, auto = HL:AutoName(a) }
end

-- Ends the activity under way; true if it was kept
function R:Finish()
    local c = HL.char
    local a = c.current
    if not a then return false end
    self:CloseSegment()
    c.current = nil
    a.paused = nil
    self.newSeg = true
    -- drop segments with a single point
    for i = #a.segs, 1, -1 do
        if #a.segs[i].p < 4 then table.remove(a.segs, i) end
    end
    if a.yards < self.MIN_ACTIVITY then
        if HL.shownActivity == a.id then HL.shownActivity = nil end
        HL:Changed()
        return false
    end
    table.insert(c.activities, 1, a)
    while #c.activities > HL.MAX_ACTIVITIES do
        local gone = table.remove(c.activities)
        if HL.shownActivity == gone.id then HL.shownActivity = nil end
    end
    local r = c.records
    local rec = {}
    if not r.yards or a.yards > r.yards.v then r.yards = { v = a.yards, id = a.id, when = a.start } rec.yards = true end
    if not r.moving or a.moving > r.moving.v then r.moving = { v = a.moving, id = a.id, when = a.start } rec.moving = true end
    if next(rec) then a.newRecord = rec end
    self:AddShareInfo(a)
    HL.finishedThisSession = (HL.finishedThisSession or 0) + 1
    HL:Changed()
    return true
end
