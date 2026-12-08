-- Heatline: data for foreverline.de. The game can't reach the internet, so
-- Heatline writes what a character shares into the account-wide saved file
-- (WTF/Account/<ACCOUNT>/SavedVariables/Heatline.lua, table
-- HeatlineDB.foreverline); the Foreverline app reads it from there and
-- uploads it. Written on every logout and /reload. Format: docs/data-format.md
local _, ns = ...
local HL = ns.HL
local L = ns.L

local floor, max = math.floor, math.max
local concat, sort = table.concat, table.sort

HL.FOREVERLINE_LIVE = true    -- the app is out: settings then point to foreverline.de/heatline
HL.FOREVERLINE_FORMAT = 1
HL.FL_DAYS = 365              -- days with distance kept in the export
HL.FL_ACTIVITY_DAYS = 30      -- activities (with their track) from the last 30 days ...
HL.FL_MAX_ACTIVITIES = 50     -- ... at most this many

---------------------------------------------------------------------------
-- A random id for this WoW account (8 letters/digits), like Craftline's and
-- Paceline's: tells apart several WoW accounts of one Foreverline user
---------------------------------------------------------------------------
local ID_CHARS = "abcdefghijklmnopqrstuvwxyz0123456789"

function HL:AccountID()
    local db = self.db
    if type(db.account) ~= "string" or not db.account:match("^[a-z0-9]+$") or #db.account ~= 8 then
        local t = {}
        for i = 1, 8 do
            local n = math.random(1, #ID_CHARS)
            t[i] = ID_CHARS:sub(n, n)
        end
        db.account = concat(t)
    end
    return db.account
end

---------------------------------------------------------------------------
-- Compact text encodings (quick to write at logout, small in the file)
---------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"

local function Base36(n)
    if n == 0 then return "0" end
    local t = {}
    while n > 0 do
        local d = n % 36
        t[#t + 1] = B36:sub(d + 1, d + 1)
        n = (n - d) / 36
    end
    return string.reverse(concat(t))
end
HL.Base36 = Base36

-- Heat cells: cell indexes sorted, each written as the gap to the one before
-- (the first as itself), in base 36; a count above 1 follows after a dot.
-- { [5] = 1, [6] = 3, [40] = 1 }  ->  "5,1.3,y"
function HL.EncodeCells(cells)
    local idx = {}
    for k in pairs(cells) do idx[#idx + 1] = k end
    sort(idx)
    local out, last = {}, 0
    for i, k in ipairs(idx) do
        local v = cells[k]
        local s = Base36(k - last)
        if v > 1 then s = s .. "." .. Base36(floor(v)) end
        out[i] = s
        last = k
    end
    return concat(out, ",")
end

-- A track: points as whole numbers 0-10000 (map position x 10000), x and y
-- alternating, comma-separated: { 0.1234, 0.5, 0.13, 0.51 } -> "1234,5000,1300,5100"
function HL.EncodeTrack(p)
    local out = {}
    for i = 1, #p do out[i] = floor(p[i] * 10000 + 0.5) end
    return concat(out, ",")
end

---------------------------------------------------------------------------
-- The export of the character playing
---------------------------------------------------------------------------
function HL:CharKey()
    local info = self.char.info or {}
    local name = info.name or (UnitName and UnitName("player")) or "?"
    local realm = info.realm or (GetRealmName and GetRealmName()) or ""
    return realm ~= "" and (name .. "-" .. realm) or name
end

-- Sharing this character on foreverline.de (on unless switched off)
function HL:Shares()
    return self.char.share ~= false
end

function HL:SetShare(on)
    self.char.share = on and true or false
    self:Changed()
end

local function Copy(t)
    local o = {}
    for k, v in pairs(t or {}) do o[k] = v end
    return o
end

local function ActivityExport(a)
    local segs = {}
    for _, seg in ipairs(a.segs or {}) do
        if #seg.p >= 4 then
            segs[#segs + 1] = { map = seg.map, mode = seg.mode, p = HL.EncodeTrack(seg.p) }
        end
    end
    return {
        id = a.id, name = a.name, auto = a.share and a.share.auto or HL:AutoName(a),
        start = a.start, stop = a.stop, yards = floor(a.yards + 0.5), moving = floor(a.moving + 0.5),
        manual = a.manual or nil, modes = Copy(a.modes), zones = Copy(a.zones), segs = segs,
        records = a.newRecord and Copy(a.newRecord) or nil,
    }
end

function HL:ForeverlineChar(now)
    now = now or time()
    local c = self.char
    local info = c.info or {}
    local maps = {}
    for mapID, g in pairs(c.maps) do
        if g.n > 0 then
            local w, h = self:MapYards(mapID)
            maps[mapID] = {
                name = self:MapName(mapID), w = floor(w + 0.5), h = floor(h + 0.5),
                cols = g.cols, rows = g.rows, n = g.n,
                yards = floor(g.yards + 0.5), seconds = floor(g.seconds + 0.5),
                cells = HL.EncodeCells(g.cells),
            }
        end
    end
    local days = {}
    local oldest = HL.DayKey(now - self.FL_DAYS * 86400)
    for key, y in pairs(c.days) do
        if key >= oldest and y >= 1 then days[key] = floor(y + 0.5) end
    end
    local acts = {}
    local from = now - self.FL_ACTIVITY_DAYS * 86400
    for _, a in ipairs(c.activities) do          -- newest first
        if #acts >= self.FL_MAX_ACTIVITIES or (a.stop or 0) < from then break end
        acts[#acts + 1] = ActivityExport(a)
    end
    local t = c.total
    return {
        name = info.name, realm = info.realm, class = info.class, updated = now,
        total = { yards = floor(t.yards + 0.5), moving = floor(t.moving + 0.5), modes = Copy(t.modes) },
        days = days, maps = maps, activities = acts,
    }
end

-- Writes (or, when the character doesn't share, removes) the character's
-- entry. Other characters' entries stay as they were at their last logout.
function HL:WriteForeverline(now)
    if not (self.db and self.char) then return end
    local fl = self.db.foreverline
    if type(fl) ~= "table" or fl.format ~= self.FOREVERLINE_FORMAT then
        fl = { chars = {} }
        self.db.foreverline = fl
    end
    fl.format = self.FOREVERLINE_FORMAT
    fl.account = self:AccountID()
    fl.locale = ns.locale or (GetLocale and GetLocale()) or "enUS"
    fl.addonVersion = self.version
    if type(fl.chars) ~= "table" then fl.chars = {} end
    local key = self:CharKey()
    if self:Shares() then
        local ok, entry = pcall(self.ForeverlineChar, self, now)
        if ok then fl.chars[key] = entry end
    else
        fl.chars[key] = nil
    end
end

-- The line under the switch in the settings
function HL:ForeverlineStatus()
    if not self:Shares() then return L["This character is not shared."] end
    if self.FOREVERLINE_LIVE then return L["Shared with the Foreverline app: foreverline.de/heatline"] end
    return L["Goes up as soon as the Foreverline app is out."]
end
