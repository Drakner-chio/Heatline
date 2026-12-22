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

Step("a long gap doesn't turn a port into a walk")
NOW = NOW + 30            -- e.g. a loading screen
POS.y = POS.y + 0.4       -- 400 yards on
before = c.total.yards
Tick()
Eq(c.total.yards, before, "400 yards after 31 seconds is a port")
Walk(1, 0, -1)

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

---------------------------------------------------------------------------
-- 0.2: ways of travel, filters, activities by hand (fresh data)
HL:ClearAll()
c = HL.char
CLOCK = CLOCK + 86400

Step("grids per way of travel")
POS.map, POS.x, POS.y = 1, 0.5, 0.5
Tick()
Walk(10, 7)                 -- 70 yards on foot
PLAYER.mounted = true
Walk(10, 0, 14)             -- 140 yards mounted, north-south
PLAYER.mounted = false
local e1 = c.maps[1]
True(e1.byMode and e1.byMode.foot and e1.byMode.foot.n > 0, "foot grid")
True(e1.byMode.mount and e1.byMode.mount.n > 0, "mount grid")
Eq(e1.byMode.foot.cols, e1.cols, "same cells as the map grid")
local segs = c.current.segs
Eq(segs[#segs].mode, "mount", "segment knows its way of travel")
Eq(segs[#segs - 1].mode, "foot", "new segment when you mount up")
PLAYER.taxi = true HL.db.taxi = true
Walk(1, 0, 0) Walk(3, 0, 30)
PLAYER.taxi = false HL.db.taxi = false
Eq(e1.byMode.taxi, nil, "no heat for flight paths")

Step("filter: way of travel")
WorldMapFrame:Show()
WorldMapFrame.__mapID = 1
HL.db.filterRange, HL.db.filterMode = "all", "all"
HL:RedrawMap()
local allDots = HL.Provider.pin.heat.used
True(allDots > 0, "all")
HL:SetFilter("mode", "mount")
True(HL:HeatGrids()[1] == e1.byMode.mount, "mounted grid")
local mountDots = HL.Provider.pin.heat.used
True(mountDots > 0 and mountDots < allDots, "fewer dots mounted only")
HL:SetFilter("mode", "swim")
Eq(HL.Provider.pin.heat.used, 0, "never swam")
HL:SetFilter("mode", "all")

Step("filter: time range")
HL:SetFilter("range", "7d")
local g7 = HL:HeatGrids()[1]
True(g7 and g7.n > 0, "this week's activity drawn from its track")
True(HL:HeatGrids() == HL:HeatGrids(), "kept until something changes")
Walk(2, 7)
True(HL:HeatGrids()[1].n >= g7.n, "redrawn after moving")
HL:SetFilter("range", "today")
True(HL:HeatGrids()[1], "today")
HL:SetFilter("mode", "foot")
local gf = HL:HeatGrids()[1]
HL:SetFilter("mode", "all")
local nAll = HL:HeatGrids()[1].n
HL:SetFilter("mode", "foot")
True(gf and gf.n > 0 and gf.n < nAll, "today on foot only")
HL:SetFilter("mode", "all")
-- a week later this activity is out of range
CLOCK = CLOCK + 8 * 86400
NOW = NOW + 10
HL:SetFilter("range", "7d")
Eq(next(HL:HeatGrids()), nil, "nothing in the last 7 days")
HL:RedrawMap()
Eq(HL.Provider.pin.heat.used, 0, "no dots")
True(not HL.Provider.pin.dim:IsShown(), "no darkening without dots")
HL:SetFilter("range", "30d")
True(HL:HeatGrids()[1], "still in the last 30 days")
HL:SetFilter("range", "all")
True(HL:HeatGrids() == c.maps, "no filter: the saved grids")
Eq(HL:RangeStart("all"), nil)
local midnight = HL:RangeStart("today", CLOCK)
Eq(os.date("%H:%M:%S", midnight), "00:00:00", "today starts at midnight")

Step("filter buttons on the map")
HL:UpdateMapButton()
Eq(HL.rangeButton.label:GetText(), "All time")
HL.rangeButton:Click("LeftButton")
Eq(HL.db.filterRange, "30d", "next")
Eq(HL.rangeButton.label:GetText(), "30 days")
True(HL.rangeButton.primary, "highlighted while filtering")
HL.rangeButton:Click("RightButton")
HL.rangeButton:Click("RightButton")
Eq(HL.db.filterRange, "picked", "back wraps around")
HL.modeButton:Click("LeftButton")
Eq(HL.db.filterMode, "foot")
HL:SetFilter("range", "all") HL:SetFilter("mode", "all")
HL.db.heat = false HL:UpdateMapButton()
True(not HL.rangeButton:IsShown(), "hidden with the heatmap off")
HL.db.heat = true HL:UpdateMapButton()

Step("activities by hand")
if c.current then R:StopActivity() end
local saved = #c.activities
local a2 = R:StartActivity()
True(c.current == a2 and a2.manual, "started by hand")
True(LOG[#LOG]:find("started"), "says so")
Tick()
Walk(10, 7)
Near(a2.yards, 70, 0.01, "counts")
CLOCK = CLOCK + 3600
Tick()
True(c.current == a2, "a break doesn't end it")
HL:TogglePause()
True(a2.paused, "paused")
before = c.total.yards
Tick() Walk(10, 7)
Near(a2.yards, 70, 0.01, "nothing while paused")
Near(c.total.yards, before + 70, 0.01, "statistics go on")
local nsegs = #a2.segs
HL:TogglePause()
True(not a2.paused, "carries on")
Walk(5, 7)
Near(a2.yards, 105, 0.01, "counts again")
True(#a2.segs > nsegs, "no line across the pause")
HL:StartStop()
Eq(c.current, nil, "stopped")
Eq(c.activities[1], a2, "saved")
Eq(#c.activities, saved + 1)
True(LOG[#LOG]:find("saved"), "says so")
R:StartActivity()
Walk(1, 7)
Eq(R:StopActivity(), false, "7 yards: too short")
True(LOG[#LOG]:find("too short"), "says so")
HL:TogglePause()
True(LOG[#LOG]:find("No activity"), "nothing to pause")
R:StartActivity()
Walk(10, 7)
R:StartActivity()
Eq(c.activities[1].yards > 60, true, "starting again saves the one under way")

Step("activities only by hand")
R:StopActivity()
HL.db.autoActivities = false
Tick() Walk(10, 7)
Eq(c.current, nil, "moving starts nothing")
SlashCmdList.HEATLINE("start")
True(c.current, "/heat start")
SlashCmdList.HEATLINE("pause")
True(c.current.paused, "/heat pause")
SlashCmdList.HEATLINE("pause")
SlashCmdList.HEATLINE("stop")
Eq(c.current, nil, "/heat stop")
SlashCmdList.HEATLINE("stop")
True(LOG[#LOG]:find("No activity"), "nothing to stop")
HL.db.autoActivities = true
Tick() Walk(3, 7)
True(c.current and not c.current.manual, "automatic again")

Step("window: start, stop, pause and filters")
R:StopActivity()
HL:BuildWindow():Show()
HL:ShowPage("activities")
local ss, ps = HL.ui.startStop, HL.ui.pause
Eq(ss.label:GetText(), "Start")
True(not ps:IsShown(), "no pause without an activity")
ss:Click()
True(c.current and c.current.manual, "Start")
Eq(ss.label:GetText(), "Stop")
True(ps:IsShown())
ps:Click()
True(c.current.paused, "Pause")
Eq(ps.label:GetText(), "Carry on")
True(HL.ui.activityState:GetText():find("Paused"), "state shows it")
True(HL.ui.activityRows[1].info:GetText():find("Paused"), "row shows it")
ps:Click()
Tick() Walk(10, 7)
ss:Click()
Eq(c.current, nil, "Stop")
HL:ShowPage("settings")
s = HL.ui.settings
s.auto:Click()
Eq(HL.db.autoActivities, false, "switch")
s.auto:Click()
HL:ShowPage("heatmap")
local hm = HL.ui.heatmap
hm.filters.range["7d"]:Click()
Eq(HL.db.filterRange, "7d")
True(hm.filters.range["7d"].primary and not hm.filters.range.all.primary, "chosen one highlighted")
hm.filters.mode.mount:Click()
Eq(HL.db.filterMode, "mount")
HL:SetFilter("range", "all") HL:SetFilter("mode", "all")
True(BINDING_NAME_HEATLINE_STARTSTOP and BINDING_HEADER_HEATLINE, "key bindings")

Step("old saved data without ways of travel")
c.maps[2] = { cols = 125, rows = 125, cells = { [5] = 3 }, n = 1, yards = 10, seconds = 5 }
c.activities[#c.activities + 1] = { id = 999, start = CLOCK, stop = CLOCK, yards = 100, moving = 10, modes = {}, zones = { [2] = 100 },
    segs = { { map = 2, p = { 0.1, 0.1, 0.2, 0.1 } } } }
HL:SetFilter("mode", "foot")
Eq(HL:HeatGrids()[2], nil, "old grid has no ways of travel")
HL:SetFilter("mode", "all") HL:SetFilter("range", "7d")
True(HL:HeatGrids()[2], "old track without a way of travel shows under all")
HL:SetFilter("range", "all")
HeatlineDB.filterRange, HeatlineDB.filterMode = "forever", 3
HL:LoadSettings()
Eq(HL.db.filterRange, "all", "bad range repaired")
Eq(HL.db.filterMode, "all", "bad mode repaired")


---------------------------------------------------------------------------
Step("choosing days")
HL:ClearAll()
c = HL.char
local dayA = CLOCK
POS.map, POS.x, POS.y = 1, 0.3, 0.3
Tick() Walk(20, 7)                       -- day A: 140 yards west
CLOCK = CLOCK + 86400 * 2                -- two days later: a new activity
NOW = NOW + 100
POS.x, POS.y = 0.7, 0.7
Tick() Walk(20, 0, 7)                    -- day C: 140 yards east
R:Finish()
Eq(#c.activities, 2, "two activities")
local keyA, keyC = HL.DayKey(dayA), HL.DayKey(CLOCK)
local keyB = HL.DayKey(dayA + 86400)
Eq(#HL.DayRange(keyA, keyC), 3, "three days from A to C")
Eq(HL.DayRange(keyC, keyA)[1], keyA, "either order")
HL:SetFilter("range", "all")
HL:PickDay(keyA)
Eq(HL.db.filterRange, "days", "picking a day switches the filter")
local gA = HL:HeatGrids()[1]
True(gA and gA.n > 0, "day A shown")
local onlyA = gA.n
HL:PickDay(keyC)
True(HL:HeatGrids()[1].n > onlyA, "A and C")
HL:PickDay(keyA)
Eq(c.pickDays[keyA], nil, "second click unchooses")
True(HL:HeatGrids()[1].n < onlyA * 2 + 5, "only C now")
HL:PickDays(nil)
Eq(next(HL:HeatGrids()), nil, "no days: nothing")
HL:PickDay(keyA)
HL:PickDay(keyC, true)
True(c.pickDays[keyA] and c.pickDays[keyB] and c.pickDays[keyC], "shift-click: the days between too")
local n, yards = HL:PickedDayCount()
Eq(n, 3) Near(yards, 280, 0.01, "their distance")
HL:PickDays({ keyB })
Eq(next(HL:HeatGrids()), nil, "a day without activities")

Step("choosing activities")
HL:SetFilter("range", "all")
local first, second = c.activities[2], c.activities[1]
HL:PickActivity(second.id)
Eq(HL.db.filterRange, "picked", "picking an activity switches the filter")
local gp = HL:HeatGrids()[1]
True(gp and gp.n > 0, "the chosen one")
HL:PickActivity(first.id)
True(HL:HeatGrids()[1].n > gp.n, "both")
HL:PickActivity(first.id) HL:PickActivity(second.id)
Eq(next(HL:HeatGrids()), nil, "none chosen: nothing")
HL:UpdateMapButton()
Eq(HL.rangeButton.label:GetText(), "Chosen activities", "map button")
HL.rangeButton:Click("LeftButton")
Eq(HL.db.filterRange, "all", "cycles round to all")

Step("heatmap page: calendar and boxes")
HL:BuildWindow():Show()
HL:ShowPage("heatmap")
hm = HL.ui.heatmap
local t = os.date("*t", CLOCK)
Eq(hm.year, t.year) Eq(hm.month, t.month)
local keys, firstWday = HL.MonthDays(t.year, t.month)
True(#keys >= 28 and firstWday >= 1 and firstWday <= 7, "month layout")
local cellC
for _, cell in ipairs(hm.cells) do if cell.key == keyC then cellC = cell end end
True(cellC and cellC:IsShown(), "today's cell")
True(cellC.dist:GetText() ~= "", "shows the distance")
HL:PickDays(nil)
cellC:Click()
True(c.pickDays[keyC] and cellC.picked, "clicking chooses it")
True(hm.summary:GetText():find("1 day chosen", 1, true), "summary: " .. hm.summary:GetText())
hm.clear:Click()
Eq(next(c.pickDays), nil, "Clear")
hm.wholeMonth:Click()
Eq(select(1, HL:PickedDayCount()), #keys, "whole month")
hm.week:Click()
True(c.pickDays[HL.DayKey(CLOCK)], "this week includes today")
local m0 = hm.month
hm.next:Click()
Eq(hm.month, m0 % 12 + 1, "next month")
hm.prev:Click() hm.prev:Click()
hm.next:Click()
Eq(hm.month, m0, "and back")
HL:ShowPage("activities")
local row = HL.ui.activityRows[1]
row.pick:Click()
True(c.activities[1].pick and row.picked, "box on the row")
Eq(HL.db.filterRange, "picked")
row.pick:Click()
True(not c.activities[1].pick, "and off")
HL:SetFilter("range", "all")
LOCALE = "deDE"
Eq(NS.L["Chosen activities"], "Gewählte Touren")
LOCALE = "enUS"

---------------------------------------------------------------------------
Step("for the Discord uploader")
HL:Changed()
HL = Login()
R = NS.Recorder
c = HL.char
Eq(c.info.name, "Tankenstein") Eq(c.info.realm, "Forever") Eq(c.info.class, "WARRIOR")
HL:ClearAll()
c = HL.char
POS.map, POS.x, POS.y = 1, 0.5, 0.5
Tick() Walk(20, 7)
POS.map, POS.x, POS.y = 2, 0.5, 0.5
Tick() Walk(10, 7)
R:Finish()
local fa = c.activities[1]
Eq(fa.share.names[1], "Testland", "zone names") Eq(fa.share.names[2], "Otherland")
Eq(fa.share.sizes[1][1], 2000, "map width in yards") Eq(fa.share.sizes[1][2], 1000)
True(fa.share.auto:find("Testland"), "automatic name")
True(fa.newRecord and fa.newRecord.yards and fa.newRecord.moving, "first activity sets both records")
Eq(HL.finishedThisSession, 1)
Tick() Walk(3, 7)
CLOCK = CLOCK + 3600 Tick()
Tick() Walk(20, 7)                       -- 70 yards on map 2
R:Finish()
Eq(#c.activities, 2, "second activity")
Eq(c.activities[1].newRecord, nil, "shorter: no record")
HL:ClearAll()
c = HL.char
Eq(c.info.name, "Tankenstein", "clearing keeps who you are")
HL:BuildWindow():Show()
HL:ShowPage("activities")
HL.db.upload = false HL:RefreshWindow()
True(not HL.ui.upload:IsShown(), "no upload button unless switched on")
HL:ShowPage("settings")
HL.ui.settings.upload:Click()
Eq(HL.db.upload, true, "switch")
HL:ShowPage("activities")
True(HL.ui.upload:IsShown() and HL.ui.upload.primary, "upload button, highlighted after new activities")
local r0 = RELOADS
HL.ui.upload:Click()
Eq(RELOADS, r0 + 1, "reloads")
SlashCmdList.HEATLINE("upload")
Eq(RELOADS, r0 + 2, "/heat upload")
HL.db.upload = false

---------------------------------------------------------------------------
Step("foreverline.de export")
local function DecodeCells(text)
    local cells, idx = {}, 0
    for part in text:gmatch("[^,]+") do
        local gap, count = part:match("^(%w+)%.?(%w*)$")
        idx = idx + tonumber(gap, 36)
        cells[idx] = count ~= "" and tonumber(count, 36) or 1
    end
    return cells
end
Eq(HL.Base36(0), "0") Eq(HL.Base36(35), "z") Eq(HL.Base36(36), "10") Eq(HL.Base36(1295), "zz")
Eq(HL.EncodeCells({ [5] = 1, [6] = 3, [40] = 1 }), "5,1.3,y", "cells")
Eq(HL.EncodeCells({}), "", "no cells")
Eq(HL.EncodeTrack({ 0.1234, 0.5, 0.13, 0.51 }), "1234,5000,1300,5100", "track")
HL:ClearAll()
c = HL.char
POS.map, POS.x, POS.y = 1, 0.5, 0.5
Tick() Walk(30, 7)
PLAYER.mounted = true Walk(20, 0, 10) PLAYER.mounted = false
R:Finish()
Tick() Walk(5, 7)                       -- under way: not in the export
HeatlineDB.foreverline = nil
HeatlineDB.account = nil
HL:WriteForeverline()
local fl = HeatlineDB.foreverline
Eq(fl.format, 1) Eq(fl.locale, "enUS") Eq(fl.addonVersion, HL.version)
True(type(fl.account) == "string" and #fl.account == 8 and fl.account:match("^[a-z0-9]+$"), "account id")
local acc = fl.account
local me = fl.chars["Tankenstein-Forever"]
True(me, "entry under Name-Realm")
Eq(me.name, "Tankenstein") Eq(me.class, "WARRIOR")
Eq(me.total.yards, math.floor(c.total.yards + 0.5), "totals")
Eq(me.days[HL.DayKey(CLOCK)], math.floor(c.days[HL.DayKey(CLOCK)] + 0.5), "today")
local m1 = me.maps[1]
Eq(m1.name, "Testland") Eq(m1.w, 2000) Eq(m1.cols, c.maps[1].cols) Eq(m1.n, c.maps[1].n)
local back = DecodeCells(m1.cells)
local same = 0
for k, v in pairs(c.maps[1].cells) do Eq(back[k], v, "cell " .. k) same = same + 1 end
for _ in pairs(back) do same = same - 1 end
Eq(same, 0, "cells round trip")
Eq(#me.activities, 1, "finished activities only")
local ea = me.activities[1]
Eq(ea.id, c.activities[1].id) True(ea.auto:find("Testland"), "name")
True(ea.records and ea.records.yards, "record mark")
True(#ea.segs >= 2 and ea.segs[1].mode == "foot" and type(ea.segs[1].p) == "string", "track per way of travel")
local firstX = tonumber(ea.segs[1].p:match("^(%d+)"))
Near(firstX / 10000, c.activities[1].segs[1].p[1], 0.0001, "track points")
-- another character's entry stays; the id stays
fl.chars["Zweitchar-Forever"] = { name = "Zweitchar" }
HL:WriteForeverline()
Eq(HeatlineDB.foreverline.account, acc, "same account id")
True(HeatlineDB.foreverline.chars["Zweitchar-Forever"], "other characters stay")
-- old activities leave the export
CLOCK = CLOCK + 31 * 86400
HL:WriteForeverline()
Eq(#HeatlineDB.foreverline.chars["Tankenstein-Forever"].activities, 0, "only the last 30 days")
True(next(HeatlineDB.foreverline.chars["Tankenstein-Forever"].maps), "the heatmap stays")
-- not sharing removes the entry
HL:BuildWindow():Show()
HL:ShowPage("settings")
local sw = HL.ui.settings.share
True(sw:IsOn(), "shared by default")
True(HL.ui.settings.shareStatus:GetText():find("foreverline.de/heatline", 1, true), "status: live")
HL.FOREVERLINE_LIVE = false HL:RefreshWindow()
True(HL.ui.settings.shareStatus:GetText():find("as soon as"), "status before the app was out")
HL.FOREVERLINE_LIVE = true HL:RefreshWindow()
sw:Click()
Eq(c.share, false)
HL:WriteForeverline()
Eq(HeatlineDB.foreverline.chars["Tankenstein-Forever"], nil, "not shared: removed")
True(HL.ui.settings.shareStatus:GetText():find("not shared"), "status")
HL:ClearAll()
Eq(HL.char.share, false, "clearing keeps the choice")
HL:SetShare(true)
-- written at logout
HeatlineDB.foreverline = nil
Fire("PLAYER_LOGOUT")
True(HeatlineDB.foreverline and HeatlineDB.foreverline.chars["Tankenstein-Forever"], "written at logout")
-- a broken old block is replaced
HeatlineDB.foreverline = { format = 99, chars = "x" }
HL:WriteForeverline()
Eq(HeatlineDB.foreverline.format, 1) True(type(HeatlineDB.foreverline.chars) == "table")
c = HL.char

---------------------------------------------------------------------------
Step("explore: the data")
local X = NS.EXPLORE
local E = HL.Explore
local nz, na, keys = 0, 0, 0
for mapID, z in pairs(X.zones) do
    nz = nz + 1
    local seen = {}
    for _, a in ipairs(z.areas) do
        na = na + 1
        if a.key then
            keys = keys + 1
            True(not seen[a.key], "key once per zone " .. a.key)
            seen[a.key] = true
            True(a.x > 0 and a.x < 1 and a.y > 0 and a.y < 1, "point on the map " .. a.name)
        end
    end
end
Eq(nz, 43, "zones") Eq(na, 549, "areas") Eq(keys, 547, "areas with a map piece")
Eq(#X.continents[62355].achs, 20, "Kalimdor zones") Eq(#X.continents[62353].achs, 23, "Eastern Kingdoms zones")
for _, c in pairs(X.continents) do
    for _, ach in ipairs(c.achs) do
        local found = false
        for _, z in pairs(X.zones) do if z.ach == ach then found = true end end
        True(found, "zone for challenge " .. ach)
    end
end
local vot
for _, a in ipairs(X.zones[1411].areas) do if a.name == "Valley of Trials" then vot = a end end
Near(vot.x, 0.44, 0.03, "Valley of Trials x") Near(vot.y, 0.66, 0.03, "Valley of Trials y")

Step("explore: progress")
EXPLORED = {}
local list, done, total = E:Zone(1440)
Eq(done, 0) Eq(total, #X.zones[1440].areas)
EXPLORED[1440] = { [X.zones[1440].areas[1].key] = true, [X.zones[1440].areas[2].key] = true }
list, done = E:Zone(1440)
Eq(done, 2, "two uncovered pieces") True(list[1].done and not list[3].done)
-- an area without a map piece counts by its challenge
local tir = X.zones[1420]
local uc
for _, a in ipairs(tir.areas) do if not a.key then uc = a end end
True(uc and uc.name == "Undercity", "Undercity without a map piece")
local function TirDone() local _, d = E:Zone(1420) return d end
local before = TirDone()
CRIT_DONE[uc.crit] = true
Eq(TirDone(), before + 1, "counted by the challenge")
AREA_NAMES = { [uc.area] = "Unterstadt" }
Eq(E:AreaName(uc), "Unterstadt", "name in the game's language")
AREA_NAMES = nil
local zones, complete, n = E:Continent(62355)
Eq(n, 20) Eq(complete, 0)
ACH_DONE[855] = true                        -- Moonglade done
zones, complete = E:Continent(62355)
Eq(complete, 1, "a finished challenge counts the zone")
ACH_DONE[855] = nil

Step("explore: guided by Shortest Path Forever")
InstallSPF()
POS.map, POS.x, POS.y = 1440, 0.5, 0.5
EXPLORED = {}
E:Start({ zone = 1440 })
local tour = E:Tour()
True(tour and tour.target, "a target")
Eq(tour.via, "spf")
local r = SPF.routes[#SPF.routes]
Eq(r.owner, "Heatline") Eq(#r.stops, 1) Eq(r.stops[1].map, 1440)
True(r.stops[1].title:find(tour.target.a.name, 1, true), "title names the area")
-- the target is the nearest
local best, bd = nil, math.huge
for _, a in ipairs(X.zones[1440].areas) do
    local d = E:Distance(1440, a)
    if a.key and d < bd then best, bd = a, d end
end
Eq(tour.target.a, best, "nearest area first")
-- discovered -> next
local first = tour.target.a
EXPLORED[1440] = { [first.key] = true }
E:Tick(100)
True(LOG[#LOG - 1]:find("Discovered") or LOG[#LOG]:find("Discovered"), "says so")
True(E:Tour().target.a ~= first, "on to the next")
Eq(#SPF.routes, 2, "sent to Shortest Path again")
-- skip
local second = E:Tour().target.a
E:Skip()
True(E:Tour().target.a ~= second and E:Tour().skipped[second.key], "skipped")
-- there, but it doesn't uncover: skipped after a while
local t3 = E:Tour().target.a
POS.x, POS.y = t3.x, t3.y
E:Tick(200) E:Tick(205)
Eq(E:Tour().target.a, t3, "waits a little")
E:Tick(211)
True(E:Tour().target.a ~= t3, "then moves on")
True(LOG[#LOG]:find("wasn't discovered") or LOG[#LOG - 1]:find("wasn't discovered"), "says so")
-- refused (combat): tried again
SPF.refuse = true
E:Skip()
True(E:Tour().pending, "pending")
SPF.refuse = false
E:Tick(300)
True(not E:Tour().pending, "sent on the next check")
-- ended in Shortest Path by hand
SPF.ended = "cancelled"
E:Tick(301)
Eq(E:Tour(), nil, "stops with it")
-- all discovered
local all = {}
for _, a in ipairs(X.zones[1440].areas) do if a.key then all[a.key] = true end end
EXPLORED[1440] = all
E:Start({ zone = 1440 })
Eq(E:Tour(), nil, "nothing left")
True(LOG[#LOG]:find("every area discovered"), "says so")
EXPLORED = {}

Step("explore: a continent")
POS.map, POS.x, POS.y = 1411, 0.5, 0.5        -- in Durotar
E:Start({ continent = 62355 })
Eq(E:Tour().target.map, 1411, "nearest is in the zone you're in")
E:Stop()
Eq(E:Tour(), nil)
True(SPF.cancelled, "route taken back from Shortest Path")

Step("explore: the game's waypoint without Shortest Path")
ShortestPathForever = nil
POS.map, POS.x, POS.y = 1440, 0.5, 0.5
E:Start({ zone = 1440 })
Eq(E:Tour().via, "waypoint")
True(WAYPOINT and WAYPOINT.uiMapID == 1440 and SUPERTRACK, "map waypoint, tracked")
Near(WAYPOINT.x, E:Tour().target.a.x, 1e-9)
True(LOG[#LOG]:find("Shortest Path Forever"), "tip")
E:Stop()
Eq(WAYPOINT, nil, "waypoint cleared")

Step("explore: window and map")
HL:BuildWindow():Show()
HL:ShowPage("explore")
local xu = HL.ui.explore
local shown = 0
for _, row in ipairs(xu.rows) do if row:IsShown() then shown = shown + 1 end end
Eq(shown, 20, "Kalimdor's zones")
True(xu.cont[62355].label:GetText():find("Kalimdor"), "continent button")
xu.cont[62353]:Click()
shown = 0
for _, row in ipairs(xu.rows) do if row:IsShown() then shown = shown + 1 end end
Eq(shown, 23, "Eastern Kingdoms' zones")
xu.cont[62355]:Click()
local arow
for _, row in ipairs(xu.rows) do if row.mapID == 1440 then arow = row end end
True(arow.missing:GetText():find("Missing"), "missing areas listed")
arow.guide:Click()
Eq(E:Tour().scope.zone, 1440, "Guide starts the zone")
True(xu.status:GetText():find("Guiding"), "status")
True(xu.skip:IsShown() and xu.stop:IsShown())
xu.stop:Click()
Eq(E:Tour(), nil)
xu.guideCont:Click()
Eq(E:Tour().scope.continent, 62355, "whole continent")
E:Stop()
WorldMapFrame:Show()
WorldMapFrame.__mapID = 1440
HL:RedrawMap()
local pin = HL.Provider.pin
Eq(pin.explore.used, #X.zones[1440].areas, "a mark per missing area")
local mark = pin.explore.items[1]
mark:Click()
Eq(E:Tour().target.a, mark.area, "clicking a mark goes there")
E:Stop()
HL.db.explorePins = false HL:RedrawMap()
Eq(pin.explore.used, 0, "marks off")
HL.db.explorePins = true

Step("explore: /heat explore")
POS.map = 1440
SlashCmdList.HEATLINE("explore")
Eq(E:Tour().scope.zone, 1440, "this zone")
SlashCmdList.HEATLINE("explore skip")
SlashCmdList.HEATLINE("explore stop")
Eq(E:Tour(), nil)
SlashCmdList.HEATLINE("explore ek")
Eq(E:Tour().scope.continent, 62353)
SlashCmdList.HEATLINE("explore stop")
POS.map = 2
SlashCmdList.HEATLINE("explore")
True(LOG[#LOG]:find("Nothing to explore"), "nothing here")
POS.map = 1

---------------------------------------------------------------------------
Step("no writes to the game's own globals (taint)")
-- Assigning a Blizzard global, even to itself ("X = X or {}"), marks it as
-- touched by Heatline; secure code that reads it later (a macro running a
-- slash command, popups) is then blocked and the game blames Heatline.
-- tests/wowstub.lua records every global the addon's files assign.
local OURS = { HeatlineDB = true, HeatlineCharDB = true, HeatlinePinMixin = true }
for name in pairs(GLOBAL_WRITES) do
    if not (OURS[name] or name:match("^SLASH_HEATLINE") or name:match("^BINDING_[%u_]*HEATLINE")) then
        error("Heatline assigns the game's global " .. name)
    end
end
True(GLOBAL_WRITES.SLASH_HEATLINE1 and SlashCmdList.HEATLINE, "slash command in the game's own table")

Step("clearing")
HL.char.maps[1] = HL.char.maps[1] or Grid.New(2000, 1000)
HL:ClearZone(1)
Eq(HL.char.maps[1], nil, "zone cleared")
HL:ClearAll()
Eq(#HL.char.activities, 0, "activities gone")
Eq(HL.char.total.yards, 0, "totals gone")
Eq(HeatlineCharDB, HL.char, "saved table replaced")

print("ALL TESTS PASSED")
