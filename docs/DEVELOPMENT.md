# Heatline – development notes

Everything that is only relevant for working on Heatline. The player-facing description is the [README](../README.md).

## Releasing

Same as Gatherline: **Actions → Release → Run workflow**, enter a version like `0.1.0` or `0.1.0-beta1`. The workflow runs the tests, creates the tag, builds the zip with the [BigWigs Packager](https://github.com/BigWigsMods/packager) (`.pkgmeta`: no libraries; `README.md`, `docs/`, `tests/`, `tools/` and `media/icon-400.png` stay out of the zip; `## Version: @project-version@` comes from the tag; `CHANGELOG.md` is the release notes) and attaches it to a GitHub release. Or push a tag `v0.1.0` yourself.

Stores: CurseForge project 1842566 (`## X-Curse-Project-ID` in `Heatline.toc`, secret `CF_API_KEY` set). For Wago add `## X-Wago-ID: …` and the secret `WAGO_API_TOKEN` under *Settings → Secrets and variables → Actions*. Game version on CurseForge: WoW Forever only. The CurseForge description is [`curseforge.md`](curseforge.md), the logo (400 × 400) `media/icon-400.png`.

## Tests

```bash
lua5.1 tests/run.lua
```

Also run by GitHub Actions on every push (`tests.yml`) and before every release. `tests/wowstub.lua` fakes the game and loads the addon's files in an environment that notes every global they assign (`GLOBAL_WRITES`); a test fails if Heatline assigns any of the game's own globals (taint: even `SlashCmdList = SlashCmdList or {}` gets macros blocked). It fakes: frames take any method (a field never set reads as a no-op function), sliders and scroll frames remember values, `C_Map` with three maps (1 Testland 2000 × 1000 yards inside 10 Continent at its left half, 2 Otherland 1000 × 1000), the player's position in `POS`, `NOW` (GetTime) and `CLOCK` (time()), tickers kept in `TICKERS`, and a world map that builds pins from the mixin.

## foreverline.de

`Foreverline.lua`: at every logout/reload `HL:WriteForeverline()` puts the playing character's export into `HeatlineDB.foreverline.chars["Name-Realm"]` (account-wide file, where the Foreverline app reads), or removes it when the character doesn't share (`char.share == false`). Random `HeatlineDB.account`. Format and rules: [data-format.md](data-format.md); Python reference decoder `discord-bot/foreverline_format.py`. `HL.FOREVERLINE_LIVE` switches the settings text once the app is out.

## Discord bot

`discord-bot/` (not in the addon zip), set up the same way as NameScore's: bot in Docker on Unraid (`ghcr.io/drakner-chio/heatline-discord`, port 8788 on the server, `bot.env`), PowerShell uploader with `Test.cmd` / `Install.cmd` / `Uninstall.cmd` that sends each character's whole `Heatline.lua` to `POST /upload?file=<path>`; the bot parses it (`luadata.py`), keeps which activities it has seen (`store.py`) and posts the new ones (`bot.py`, picture `render.py`). Setup: [discord-bot/README.md](../discord-bot/README.md). The addon side: `R:AddShareInfo(a)` stores `a.share = { names, sizes, auto }` and `a.newRecord` when an activity finishes; `char.info` (name, realm, class) at login; `db.upload` shows *Upload now* (`HL:UploadNow()` → `ReloadUI()`). Tests: `cd discord-bot && python -m pytest -q` (with lua5.1, `tests/make_saved.lua` records real addon data); workflow `discord-bot.yml`.

## Testing in the game

- New files (textures, Lua files) are only picked up after restarting WoW; `/reload` is not enough.
- Errors: BugSack + BugGrabber.

## Files

- `Heatline.toc` — interface 16001 (WoW Forever 1.60.1). `HeatlineDB` (settings, account wide), `HeatlineCharDB` (data, per character).
- `Locale.lua`, `Locale_deDE.lua` — `ns.L`: `L["English text"]`, the key itself without a translation. `ns.locale` overrides `GetLocale()` (tests).
- `Bindings.xml` — key bindings (start/stop, pause, heatmap, window); names in `Core.lua` (`BINDING_NAME_HEATLINE_*`).
- `Grid.lua` — pure Lua. A map's grid: `cols` × `rows` cells of about `CELL_YARDS` (8) yards (32–1024 each way), `cells` = `{ [index] = count }` (index = row * cols + col, 0-based, only visited cells), `n` (cells visited), `yards`, `seconds`. `Mark(grid, x1, y1, x2, y2, last)` counts each cell on the line once (steps of half a cell; `last` = cell counted just before, so walking through a cell counts it once). `Bin(sources, binsX, binsY, maxBins)` gathers cells into display bins (max per bin), halving the bins until at most `maxBins`. `Percentile`. `ModeGrid(grid, mode)`: `grid.byMode[mode]`, the same cells counted per way of travel (since 0.2; not for flight paths).
- `Core.lua` — `HL` (`_G.Heatline`), `DEFAULTS`, `LoadSettings` (repairs wrong types), `MapYards(mapID)` (`C_Map.GetMapWorldSize`, else world positions of the corners, else 1500 × 1000), `MapEntry`, formatting (`Distance` in m/km with a decimal comma in German, `Duration`, `Percent`, `DateText`, `DayKey`), activity names (`AutoName`: time of day × walk/ride × main zone), rename/delete, clearing, `/heat`, events.
- `Recorder.lua` — a 1 s ticker. `Position()` (nil in instances, for secret values or 0,0), `Mode()` (taxi, swim, fly, mount, foot). A reading less than `MOVE_MIN` (0.8 yards) from the last is standing; more than `max(JUMP_MIN 60, min(dt, 3 s) × MAX_SPEED 80)` is a port (dt capped so a loading screen doesn't make a jump count) (`Break`: new track segment, no distance). Map changes also break. `Moved` adds to the grid (not for flight paths), map, totals, day and activity. Activities: `{ id, name?, start, stop, lastMove, yards, moving, modes = { [mode] = yards }, zones = { [mapID] = yards }, segs = { { map, p = { x1, y1, ... } } } }`, a track point every `TRACK_YARDS` (12), rounded to 4 places. Segments carry `mode` (since 0.2; a new segment when it changes). Automatic activities only when `db.autoActivities`. By hand: `StartActivity` (ends the one under way, `a.manual = true`), `StopActivity` (true if kept), `TogglePause` (`a.paused`: the activity takes in nothing, totals and heat go on; carrying on starts a new segment). `CheckIdle` finishes the activity (not manual or paused ones) after `db.idleMinutes` without moving (also at login, so `/reload` keeps it going); under `MIN_ACTIVITY` (50 yards) it's dropped. Up to `MAX_ACTIVITIES` (300) are kept; records (`records.yards`, `records.moving` with `v`, `id`, `when`) survive their activity.
- `Stats.lua` — `TopZones`, `LastDays`, `ThisWeek` (since Monday), `BestDay`, `DayText`.
- `Map.lua` — filters: `db.filterRange` (all, 30d, 7d, today, days = `char.pickDays` set of day keys, picked = activities with `a.pick`; `HL:ActivityInRange`, `PickDay`, `PickDays`, `PickActivity`, `DayRange` in `Core.lua`) and `db.filterMode` (all, foot, mount, swim, fly); `HeatGrids()` gives the grids by map: no filter the saved ones, all time + a way of travel their `byMode` grids, a time range grids drawn from the tracks of the activities whose `stop` is in it (cached by filters, `HL.dataVersion` and the day). Palettes (stops from cold to hot), `HeatLevel` (log scale up to the 97th percentile), the world map pin (`HeatlinePinTemplate` in `Map.xml`, data provider like Gatherline's) with pools for heat dots (`media/Dot.tga`, ADD blend, `DOT_OVERLAP` 1.8 bins wide), a darkening texture (only when dots are drawn) and the track lines/dots of `HL.shownActivity`. Bins: `canvas width × canvas scale / dotPx` across, no finer than the finest grid, at most `MAX_BINS` (4000); redrawn on zoom (`OnCanvasScaleChanged`). Shows the map's own grid plus its descendants' (`C_Map.GetMapChildrenInfo(mapID, nil, true)` + `GetMapRectOnMap`). While the map is open a 3 s ticker redraws when something was recorded (`HL.dirty`). The button at the world map's bottom left, the two filter buttons beside it.
- `Theme.lua` — flat dark widgets with the ember accent `ff6a2b`: `Text`, `Button` (`SetPrimary`, `SetDanger`, `SetLabel`), `Card`, `Switch`, `Slider`, `Scroll`, `Confirm`, `AskText` (StaticPopups).
- `Window.lua` — the window (Activities, Heatmap (filters and the month calendar, `HL.MonthDays`), Statistics, Settings; `HL.ui` keeps the widgets the tests use) and the minimap button.
- `tools/make_media.py` — draws `media/Dot.tga`, `media/Logo.tga` and `media/icon-400.png` (needs Pillow).

## Not yet seen in game

Everything (first version). Worth checking first: that `C_Map.GetPlayerMapPosition` works in the open world on Forever (and what happens in cities and caves), the heat dots' look (ADD blend on bright maps, sizes when zoomed, darkening), redraw speed on a zone with lots of data and on the continent, the track lines, the world map button's place (bottom left, might sit under other buttons), the slider widget and the rename popup (`editBox` vs `EditBox`), the distances against real yards.
