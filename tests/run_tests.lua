-- Heatline tests (run by tests/run.lua with the fake game API)

local function Step(name) print("STEP " .. name) end
local function Eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function Near(a, b, tol, what)
    if math.abs(a - b) > tol then error((what or "value") .. ": expected ~" .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function True(v, what) if not v then error((what or "condition") .. " failed", 2) end end

local function Login()
    LoadAddon()
    Fire("ADDON_LOADED", "Heatline")
    Fire("PLAYER_LOGIN")
    return NS.HL
end

---------------------------------------------------------------------------
Step("loading and logging in")
local HL = Login()
local R = NS.Recorder
local Grid = NS.Grid
True(HL.db and HL.char, "saved data")
Eq(HL.db.record, true, "record default")
Eq(HL.db.palette, "ember", "palette default")
Eq(HL.version, "1.0.0-test", "version")
True(WorldMapFrame.provider == HL.Provider, "data provider added")
True(#TICKERS >= 2, "recorder and map tickers")
True(SlashCmdList.HEATLINE, "slash command")
True(HL.minimapButton, "minimap button")
True(HL.mapButton, "world map button")

---------------------------------------------------------------------------
Step("the grid")
local g = Grid.New(2000, 1000)
Eq(g.cols, 250, "cols")
Eq(g.rows, 125, "rows")
local small = Grid.New(10, 10)
Eq(small.cols, Grid.MIN_CELLS, "small maps get a minimum")
-- 10 cells to the right along one row
local last = Grid.Mark(g, 0.5 / 250, 0.5 / 125, 10.5 / 250, 0.5 / 125)
Eq(g.n, 11, "cells marked once each")
for c = 0, 10 do Eq(g.cells[c], 1, "cell " .. c) end
Grid.Mark(g, 10.5 / 250, 0.5 / 125, 0.5 / 250, 0.5 / 125, last)
Eq(g.cells[10], 1, "the cell we're in isn't counted twice in a row")
Eq(g.cells[0], 2, "walking back counts again")
Eq(g.n, 11, "no new cells")
Eq(Grid.Cell(g, 1, 1), 125 * 250 - 1, "edge clamps to the last cell")
local cx, cy = Grid.Center(g, 251)
Near(cx, 1.5 / 250, 1e-9, "center x") Near(cy, 1.5 / 125, 1e-9, "center y")
Near(Grid.Explored(g), 11 / (250 * 125), 1e-12, "explored")

---------------------------------------------------------------------------
Step("binning")
local bins, usedX, top = Grid.Bin({ { grid = g } }, 250, 125, 100000)
Eq(#bins, 11, "one bin per cell at full size")
Eq(top, 2, "highest")
bins, usedX = Grid.Bin({ { grid = g } }, 250, 125, 3)
True(#bins <= 3, "coarsened to the limit")
True(usedX < 250, "coarser columns")
bins = Grid.Bin({ { grid = g, rect = { 0.5, 1, 0, 0.5 } } }, 100, 100, 1000)
for _, b in ipairs(bins) do True(b[1] >= 0.5 and b[2] < 0.5, "child grid placed in its rect") end
bins = Grid.Bin({ { grid = g } }, 5, 5, 1000)
Eq(#bins, 1, "all 11 cells in one coarse bin")
Near(bins[1][1], 5.5 / 250, 1e-9, "dot at the middle of its cells, not of the bin")
Eq(Grid.Percentile({ { 0, 0, 1 }, { 0, 0, 5 }, { 0, 0, 3 } }, 0.5), 3, "percentile")
Eq(Grid.Percentile({}, 0.9), 0, "percentile of nothing")

---------------------------------------------------------------------------
Step("colours")
local r, gg, b = HL.PaletteColor("ember", 0)
Near(r, 0.45, 1e-9) Near(b, 0.55, 1e-9)
r, gg, b = HL.PaletteColor("ember", 1)
Eq(r, 1) Eq(gg, 1)
r = HL.PaletteColor("nope", 0.5)
True(r > 0, "unknown palette falls back")
Eq(HL.HeatLevel(5, 1), 1, "top 1")
Near(HL.HeatLevel(10, 10), 1, 1e-9)
True(HL.HeatLevel(1, 100) < 0.2, "rare is cold")

---------------------------------------------------------------------------
-- Walking: each tick is one second; map 1 is 2000 x 1000 yards
local function Tick() NOW = NOW + 1 CLOCK = CLOCK + 1 R:Tick() end
local function Walk(n, yx, yy)
    for _ = 1, n do
        POS.x = POS.x + (yx or 0) / 2000
        POS.y = POS.y + (yy or 0) / 1000
        Tick()
    end
end

Step("recording a walk")
POS.map, POS.x, POS.y = 1, 0.5, 0.5
Tick()   -- first reading
Walk(20, 7)
local c = HL.char
Near(c.total.yards, 140, 0.01, "total yards")
Near(c.total.moving, 20, 0.01, "moving seconds")
Near(c.total.modes.foot, 140, 0.01, "on foot")
local a = c.current
True(a, "activity under way")
Near(a.yards, 140, 0.01, "activity yards")
Near(a.zones[1], 140, 0.01, "zone yards")
local e = c.maps[1]
True(e and e.n >= 17 and e.n <= 20, "about 140/8 cells, got " .. tostring(e and e.n))
Near(e.yards, 140, 0.01, "map yards")
Near(c.days[HL.DayKey(CLOCK)], 140, 0.01, "today")
Eq(#a.segs, 1, "one track segment")
True(#a.segs[1].p >= 2 * 11, "a point every 12 yards")
True(HL.dirty, "map marked for redraw")
Eq(c.records.yards, nil, "no finished record yet")
Near(HL:Records().yards.v, 140, 0.01, "but the running activity counts")
Eq(HL:Records().moving.id, a.id, "time record too")

Step("standing still")
local before = c.total.yards
for _ = 1, 5 do Tick() end
Eq(c.total.yards, before, "no distance")
Near(c.total.moving, 20, 0.01, "no moving time")

Step("a port doesn't count")
POS.x = POS.x + 0.3
Tick()
Eq(c.total.yards, before, "no distance for 600 yards in a second")
Walk(3, 0, 7)
Near(c.total.yards, before + 21, 0.01, "walking on counts")
Eq(#a.segs, 2, "new track segment after the port")

Step("flight paths")
PLAYER.taxi = true
local cells = e.n
before = c.total.yards
Walk(5, -30)
Eq(c.total.yards, before, "flight paths off: nothing")
HL.db.taxi = true
Walk(5, -30)
Near(c.total.yards, before + 120, 0.01, "flight paths on: counted (first reading starts)")
Near(c.total.modes.taxi, 120, 0.01, "as flight paths")
Eq(e.n, cells, "but not on the heatmap")
PLAYER.taxi = false
HL.db.taxi = false

Step("mounted")
PLAYER.mounted = true
Walk(1, 0, 1)   -- picks up the thread after the flight
Walk(4, 14)
Near(c.total.modes.mount, 57, 0.01, "mounted yards")
PLAYER.mounted = false

Step("no position (instance)")
POS.x = nil
Tick()
True(R.last == nil, "thread lost")
POS.x, POS.y = 0.3, 0.3
Tick()
Walk(2, 7)

Step("another map")
local segs = #a.segs
POS.map, POS.x, POS.y = 2, 0.2, 0.2
Tick()
Walk(10, 0, 0)   -- standing
POS.x = 0.2
for _ = 1, 5 do POS.x = POS.x + 7 / 1000 Tick() end
Near(a.zones[2], 35, 0.01, "yards in map 2 (1000 yards wide)")
Eq(a.segs[#a.segs].map, 2, "segment on map 2")
True(#a.segs > segs, "new segment")
True(c.maps[2] and c.maps[2].n > 0, "map 2 heat")

Step("a break ends the activity")
local id = a.id
CLOCK = CLOCK + 11 * 60
Tick()
Eq(c.current, nil, "finished")
Eq(c.activities[1], a, "saved, newest first")
Eq(c.records.yards.id, id, "distance record")
Eq(c.records.moving.id, id, "time record")
local stopped = a.stop
POS.map, POS.x, POS.y = 1, 0.5, 0.5
Tick()
Walk(10, 7)
True(c.current and c.current.id ~= id, "a new activity")
Eq(a.stop, stopped, "the old one stays finished")

Step("short activities are dropped")
CLOCK = CLOCK + 11 * 60
Tick()
Eq(#c.activities, 2, "70 yards is an activity")
Tick()
Walk(3, 7)
CLOCK = CLOCK + 11 * 60
Tick()
Eq(#c.activities, 2, "21 yards isn't")
Eq(c.current, nil, "none under way")

Step("names")
LOCALE = "enUS"
local name = HL:ActivityName(c.activities[2])
True(name:find(" in Testland$"), "english name: " .. name)
True(name:find("walk") or name:find("ride"), "walk or ride: " .. name)
LOCALE = "deDE"
name = HL:ActivityName(c.activities[2])
True(name:find("in Testland$") and (name:find("runde") or name:find("ausritt")), "german name: " .. name)
LOCALE = "enUS"
HL:RenameActivity(c.activities[2].id, "  Bergtour  ")
Eq(HL:ActivityName(c.activities[2]), "Bergtour", "renamed and trimmed")
HL:RenameActivity(c.activities[2].id, "")
True(HL:ActivityName(c.activities[2]):find("Testland"), "empty name goes back to the auto name")

Step("formatting")
Eq(HL.Distance(1094), "1.0 km")
Eq(HL.Distance(50), "46 m")
Eq(HL.Duration(3725), "1 h 02 min")
Eq(HL.Duration(59), "59 s")
Eq(HL.Duration(600), "10 min")
Eq(HL.Percent(0.123), "12.3%")
LOCALE = "deDE"
Eq(HL.Distance(1094), "1,0 km")
Eq(HL.Percent(0.123), "12,3 %")
Eq(HL.DayText("2026-11-30"), "30.11.2026")
LOCALE = "enUS"

Step("statistics")
local zones = HL:TopZones()
Eq(zones[1].mapID, 1, "most yards first")
Eq(zones[2].mapID, 2)
local days = HL:LastDays(14)
Eq(#days, 14)
Eq(days[14].key, HL.DayKey(CLOCK), "today last")
True(HL:ThisWeek() >= days[14].yards, "this week includes today")
local bestKey, bestYards = HL:BestDay()
True(bestKey and bestYards > 0, "best day")
Eq(HL:ActivityCount(), 2)

---------------------------------------------------------------------------
Step("world map heat")
WorldMapFrame:Show()
WorldMapFrame.__mapID = 1
HL:RedrawMap()
local pin = HL.Provider.pin
True(pin.heat.used > 0, "heat dots drawn")
local dots = pin.heat.used
True(pin.dim:IsShown(), "map darkened")
Near(pin.dim.__alpha, 0.3, 1e-9, "darkening")
local t = pin.heat.items[1]
True(t.__color and t.__color[4] > 0, "tinted")
WorldMapFrame.__scale = 4
pin:OnCanvasScaleChanged()
True(pin.heat.used >= dots, "zoomed in: at least as many dots")
WorldMapFrame.__scale = 1
HL.db.dim = 0
HL:RedrawMap()
True(not pin.dim:IsShown(), "no darkening at 0")
HL.db.dim = 30
HL.db.heat = false
HL:RedrawMap()
Eq(pin.heat.used, 0, "heat off")
True(not pin.dim:IsShown(), "no darkening without heat")
HL.db.heat = true

Step("heat on the continent")
WorldMapFrame.__mapID = 10
HL:RedrawMap()
True(pin.heat.used > 0, "child zone's heat on the continent")
for i = 1, pin.heat.used do
    local p = pin.heat.items[i].__points[1]
    True(p[4] < 500, "in the left half (x " .. p[4] .. ")")
end
WorldMapFrame.__mapID = 2
HL:RedrawMap()
True(pin.heat.used > 0, "map 2")

Step("no more dots than the limit")
local big = Grid.New(8000, 8000)
for i = 0, 40000 do big.cells[i * 7] = (i % 13) + 1 end
big.n = 40001
c.maps[1] = big
WorldMapFrame.__mapID = 1
WorldMapFrame.__scale = 8
HL:RedrawMap()
True(pin.heat.used <= HL.MAX_BINS, "capped: " .. pin.heat.used)
True(pin.heat.used > 100, "but plenty")
WorldMapFrame.__scale = 1
c.maps[1] = e

Step("an activity's track")
local act = c.activities[1]
HL:ShowActivity(act.id)
Eq(HL.shownActivity, act.id)
Eq(WorldMapFrame.__mapID, HL:MainZone(act), "map opened at the main zone")
True(pin.lines.used > 0, "track lines")
Eq(pin.dots.used, 2, "start and finish")
HL:ShowActivity(act.id)
Eq(HL.shownActivity, nil, "second click hides it")
Eq(pin.lines.used, 0, "no lines")

---------------------------------------------------------------------------
Step("the window")
HL:ToggleWindow()
local win = HL.window
True(win:IsShown(), "open")
local rows = HL.ui.activityRows
Eq(#rows, 2, "a row per activity")
True(rows[1].name:GetText() ~= "", "names shown")
True(not HL.ui.activityEmpty:IsShown(), "no empty note")
rows[1].map:Click()
Eq(HL.shownActivity, rows[1].id, "Map shows the track")
Eq(rows[1].map.label:GetText(), "Hide", "button now hides")
rows[1].map:Click()
HL:ShowPage("stats")
local st = HL.ui.stats
Eq(st.distance:GetText(), HL.Distance(c.total.yards), "total distance")
True(st.rec[1]:GetText():find(HL.Distance(c.records.yards.v), 1, true), "record shown")
Eq(st.zones[1].name:GetText(), "Testland", "top zone")
HL:ShowPage("settings")
local s = HL.ui.settings
True(s.record:IsOn(), "record switch on")
s.record:Click()
Eq(HL.db.record, false, "switched off")
s.record:Click()
Eq(HL.db.record, true, "and on")
s.alpha.slider:SetValue(55)
Eq(HL.db.alpha, 55, "opacity slider")
s.palettes.ice:Click()
Eq(HL.db.palette, "ice", "palette")
True(s.palettes.ice.primary and not s.palettes.ember.primary, "chosen palette highlighted")
s.minimap:Click()
Eq(HL.db.minimap, false, "minimap button off")
True(not HL.minimapButton:IsShown(), "hidden")
s.minimap:Click()

Step("renaming and deleting from the window")
HL:ShowPage("activities")
local victim = rows[2].id
rows[2].ren:Click()
local dlg = StaticPopupDialogs.HEATLINE_TEXT
local box = NewObj("EditBox")
box:SetText("Abendtour")
dlg.OnAccept({ editBox = box })
Eq(HL:FindActivity(victim).name, "Abendtour", "renamed")
c.records.yards.id = victim
rows[2].del:Click()
True(POPUPS[#POPUPS].text:find("Abendtour", 1, true), "asks first")
StaticPopupDialogs.HEATLINE_CONFIRM.OnAccept()
Eq(HL:FindActivity(victim), nil, "deleted")
Eq(#c.activities, 1)
Eq(c.records.yards.id, nil, "record keeps its value, loses the link")
True(c.records.yards.v > 0)
Eq(#rows, 2) True(not rows[2]:IsShown(), "row hidden")
HL:ShowPage("stats")
True(st.rec[1]:GetText():find(HL.Distance(c.records.yards.v), 1, true), "record without its activity")

---------------------------------------------------------------------------
Step("slash commands")
SlashCmdList.HEATLINE("rec")
Eq(HL.db.record, false)
SlashCmdList.HEATLINE("rec")
Eq(HL.db.record, true)
SlashCmdList.HEATLINE("map")
Eq(HL.db.heat, false)
SlashCmdList.HEATLINE("map")
SlashCmdList.HEATLINE("stats")
True(LOG[#LOG]:find("activities"), "stats line")
SlashCmdList.HEATLINE("")
True(not HL.window:IsShown(), "toggles the window")
SlashCmdList.HEATLINE("help")
True(LOG[#LOG]:find("/heat rec"), "help")

Step("paused recording")
HL.db.record = false
before = c.total.yards
Walk(5, 7)
Eq(c.total.yards, before, "nothing while paused")
HL.db.record = true

---------------------------------------------------------------------------
Step("reloading keeps the activity under way")
Tick()
Walk(10, 7)
local cur = c.current
True(cur, "under way")
local curID = cur.id
Fire("PLAYER_LOGOUT")
HL = Login()
R = NS.Recorder
c = HL.char
True(c.current and c.current.id == curID, "still under way after /reload")
Tick()
Walk(5, 7)
Near(c.current.yards, 105, 0.01, "carries on")

Step("logging in after a long break finishes it")
Fire("PLAYER_LOGOUT")
CLOCK = CLOCK + 3600
HL = Login()
R = NS.Recorder
c = HL.char
Eq(c.current, nil, "finished at login")
Eq(c.activities[1].id, curID, "saved")

Step("broken saved data is repaired")
HeatlineDB.alpha = "lots"
HeatlineDB.palette = "plaid"
HeatlineCharDB.total = nil
HeatlineCharDB.current = 5
HL = Login()
Eq(HL.db.alpha, 85, "alpha back to default")
Eq(HL.db.palette, "ember", "palette back to default")
True(type(HL.char.total) == "table", "total remade")
Eq(HL.char.current, nil, "broken activity dropped")
R = NS.Recorder

Step("secret values")
issecretvalue = function() return true end
POS.map, POS.x, POS.y = 1, 0.5, 0.5
before = HL.char.total.yards
Tick() Walk(3, 7)
Eq(HL.char.total.yards, before, "nothing recorded from secret positions")
issecretvalue = nil

Step("clearing")
HL.char.maps[1] = HL.char.maps[1] or Grid.New(2000, 1000)
HL:ClearZone(1)
Eq(HL.char.maps[1], nil, "zone cleared")
HL:ClearAll()
Eq(#HL.char.activities, 0, "activities gone")
Eq(HL.char.total.yards, 0, "totals gone")
Eq(HeatlineCharDB, HL.char, "saved table replaced")

print("ALL TESTS PASSED")
