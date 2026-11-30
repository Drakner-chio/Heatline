-- Heatline: statistics worked out from the saved data.
local _, ns = ...
local HL = ns.HL
local Grid = ns.Grid

HL.MODES = { "foot", "mount", "swim", "fly", "taxi" }
HL.MODE_NAMES = { foot = "on foot", mount = "mounted", swim = "swimming", fly = "flying", taxi = "flight paths" }

-- Number of activities, counting the one under way
function HL:ActivityCount()
    return #self.char.activities + (self.char.current and 1 or 0)
end

-- Zones by distance: list of { mapID, yards, seconds, explored }
function HL:TopZones(n)
    local out = {}
    for mapID, e in pairs(self.char.maps) do
        if (e.yards or 0) > 0 then
            out[#out + 1] = { mapID = mapID, yards = e.yards, seconds = e.seconds or 0, explored = Grid.Explored(e) }
        end
    end
    table.sort(out, function(a, b)
        if a.yards ~= b.yards then return a.yards > b.yards end
        return a.mapID < b.mapID
    end)
    if n then
        for i = #out, n + 1, -1 do out[i] = nil end
    end
    return out
end

-- The last n days, oldest first: list of { key, t, yards }
function HL:LastDays(n, now)
    now = now or time()
    local out = {}
    for i = n - 1, 0, -1 do
        local t = now - i * 86400
        local key = HL.DayKey(t)
        out[#out + 1] = { key = key, t = t, yards = self.char.days[key] or 0 }
    end
    return out
end

-- Yards since Monday
function HL:ThisWeek(now)
    now = now or time()
    local wday = tonumber(date("%w", now)) or 0   -- 0 = Sunday
    local back = (wday + 6) % 7                     -- days since Monday
    local sum = 0
    for _, d in ipairs(self:LastDays(back + 1, now)) do sum = sum + d.yards end
    return sum
end

-- The day with the most yards: key, yards
function HL:BestDay()
    local best, by = nil, 0
    for key, y in pairs(self.char.days) do
        if y > by or (y == by and best and key > best) then best, by = key, y end
    end
    return best, by
end

-- "2026-11-30" -> "30.11.2026" in German
function HL.DayText(key)
    if not key then return "" end
    local y, m, d = key:match("^(%d+)-(%d+)-(%d+)$")
    if y and ((ns.locale or (GetLocale and GetLocale())) == "deDE") then
        return d .. "." .. m .. "." .. y
    end
    return key
end

-- Records, counting the activity under way: yards / moving = { v, id, when }
function HL:Records()
    local r = self.char.records
    local a = self.char.current
    local out = { yards = r.yards, moving = r.moving }
    if a and a.yards >= (ns.Recorder and ns.Recorder.MIN_ACTIVITY or 0) then
        if not out.yards or a.yards > out.yards.v then out.yards = { v = a.yards, id = a.id, when = a.start } end
        if not out.moving or a.moving > out.moving.v then out.moving = { v = a.moving, id = a.id, when = a.start } end
    end
    return out
end
