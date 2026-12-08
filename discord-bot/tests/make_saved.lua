-- Records a few activities with the real addon (fake game) and writes
-- HeatlineCharDB (or with "account": HeatlineDB with the foreverline.de
-- export) the way WoW writes SavedVariables. Run from the repo root:
--   lua5.1 discord-bot/tests/make_saved.lua [account] > Heatline.lua
dofile("tests/wowstub.lua")
LoadAddon()
Fire("ADDON_LOADED", "Heatline")
Fire("PLAYER_LOGIN")
local HL, R = NS.HL, NS.Recorder
local function Tick() NOW = NOW + 1 CLOCK = CLOCK + 1 R:Tick() end
local function Walk(n, yx, yy)
    for _ = 1, n do POS.x = POS.x + (yx or 0) / 2000 POS.y = POS.y + (yy or 0) / 1000 Tick() end
end
POS.map, POS.x, POS.y = 1, 0.40, 0.50
Tick() Walk(30, 7) PLAYER.mounted = true Walk(40, 0, 10) Walk(30, -14) PLAYER.mounted = false
R:Finish()
CLOCK = CLOCK + 3600
Tick() Walk(20, 0, -7)
HL:RenameActivity(HL.char.current.id, 'Mit "Zitat" und Ümläut\\Backslash')
R:Finish()
Tick() Walk(5, 7)   -- under way, not finished

local out = {}
local function key(k)
    if type(k) == "string" then return string.format("[%q]", k) end
    return "[" .. tostring(k) .. "]"
end
local function val(v, indent)
    if type(v) == "table" then
        out[#out + 1] = "{\n"
        local n = #v
        for i = 1, n do
            out[#out + 1] = indent .. "\t"
            val(v[i], indent .. "\t")
            out[#out + 1] = ", -- [" .. i .. "]\n"
        end
        local keys = {}
        for k in pairs(v) do
            if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, k in ipairs(keys) do
            out[#out + 1] = indent .. "\t" .. key(k) .. " = "
            val(v[k], indent .. "\t")
            out[#out + 1] = ",\n"
        end
        out[#out + 1] = indent .. "}"
    elseif type(v) == "string" then
        out[#out + 1] = string.format("%q", v)
    else
        out[#out + 1] = tostring(v)
    end
end
local which = arg and arg[1] or "char"
if which == "account" then
    HL:WriteForeverline()
    out[#out + 1] = "\nHeatlineDB = "
    val(HeatlineDB, "")
else
    out[#out + 1] = "\nHeatlineCharDB = "
    val(HeatlineCharDB, "")
end
out[#out + 1] = "\n"
io.write(table.concat(out))
