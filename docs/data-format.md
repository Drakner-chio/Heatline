# Heatline – data for foreverline.de (format 1)

For the Foreverline app (uploader) and server. Heatline 0.5.0 and later.

WoW addons can't reach the internet. Heatline writes what a character shares into the
**account-wide** saved file on every **logout and /reload**; the Foreverline app reads it from
there and uploads it.

## Where

```
WTF/Account/<ACCOUNT>/SavedVariables/Heatline.lua      -- global table HeatlineDB
```

(Heatline's full data lives per character in `WTF/Account/<ACCOUNT>/<Realm>/<Character>/SavedVariables/Heatline.lua`
– the app does **not** need those; the export below is all there is to upload.)

## `HeatlineDB.foreverline`

```lua
HeatlineDB.foreverline = {
  format = 1,               -- this format; goes up on incompatible changes
  account = "4o226hm1",     -- random id of this WoW account (8 × a-z0-9), like Craftline/Paceline
  locale = "deDE",          -- client language: zone and activity names are in it
  addonVersion = "0.5.0",
  chars = {
    ["Tankenstein-Forever"] = {          -- Name-Realm (Name alone if the realm is unknown)
      name = "Tankenstein", realm = "Forever", class = "WARRIOR",   -- class: English token
      updated = 1796680000,              -- time() of this export (the character's last logout)
      total = { yards = 412345, moving = 98765, modes = { foot = 12000, mount = 400000, swim = 345 } },
      days = { ["2026-12-07"] = 8123, … },           -- yards per day, last 365 days
      maps = {
        [1437] = {                       -- uiMapID
          name = "Flusslande",           -- zone name in `locale`
          w = 4150, h = 2770,            -- size in yards (east-west, north-south)
          cols = 519, rows = 347,        -- grid: cells of about 8 yards
          n = 2210,                      -- cells visited
          yards = 82000, seconds = 15000,
          cells = "c1c,1,1,1.3,6y,…",    -- see below
        },
      },
      activities = {                     -- finished ones, newest first, last 30 days, at most 50
        {
          id = 12, start = 1796670000, stop = 1796672000,   -- time()
          name = "Bergtour",             -- only if renamed in the game
          auto = "Abendausritt in Flusslande",              -- automatic name (in `locale`)
          yards = 8600, moving = 1320, manual = true,       -- manual: started by hand
          modes = { mount = 8300, foot = 300 },             -- yards per way of travel
          zones = { [1437] = 8600 },                        -- yards per uiMapID
          records = { yards = true, moving = true },        -- set a new record (only if so)
          segs = { { map = 1437, mode = "mount", p = "1234,5000,1300,5100,…" }, … },
        },
      },
    },
  },
}
```

Ways of travel (`modes`, `mode`): `foot`, `mount`, `swim`, `fly`, `taxi` (flight paths – never on the
heatmap). Distances are yards (× 0.9144 = metres), times seconds.

### `cells` – the heatmap of a map

The cells visited, with how often the character went through each:

- A cell's **index** is `row * cols + col` (0-based; col from the west, row from the north). Its middle
  as a map position is `x = (col + 0.5) / cols`, `y = (row + 0.5) / rows` (0..1, like the game's map
  coordinates; multiply by `w`/`h` for yards).
- The text lists the indexes **sorted**, each as the **gap to the one before** (the first as itself), in
  **base 36** (`0-9a-z`), comma-separated. A count above 1 follows after a dot (base 36).

```
"5,1.3,y"   →   cell 5 once, cell 6 three times, cell 40 once
```

### `p` – an activity's track

Map positions of the segment's `map` as whole numbers 0–10000 (position × 10000), x and y
alternating, comma-separated: `"1234,5000,1300,5100"` → (0.1234, 0.5), (0.13, 0.51). A point every
~12 yards; a new segment on a new map, way of travel, port or pause.

Reference decoder (Python) with tests against data written by the real addon:
[`discord-bot/foreverline_format.py`](../discord-bot/foreverline_format.py).

## Rules for app and server

- **Upload every entry in `chars`.** A character the player doesn't share (*Settings → foreverline.de →
  Share this character*, on by default) is **removed** from `chars` at its next logout → remove it on
  the site too.
- An entry is the character's state at its **last logout**; other characters' entries stay as they were.
  `updated` tells when.
- Key for a character on the server: `account` + `Name-Realm`, together with the uploading
  Foreverline user.
- Only own data: Heatline records only the character itself, nothing from other players.
- The file can be edited by hand: check plausibility (speeds, sizes) on the server.
- A Lua reader may turn tables whose keys are exactly 1..n into lists (e.g. `maps` with only map 1);
  `by_id()` in the reference decoder handles that.
- A new incompatible format → `format` goes up; the Heatline chat says so.

## In the game

*Settings → foreverline.de*: **Share this character on foreverline.de** (per character, on by default)
with a status line. Until the app is out it says "Goes up as soon as the Foreverline app is out";
for the launch set `HL.FOREVERLINE_LIVE = true` (`Foreverline.lua`), then it points to
`foreverline.de/heatline`.

## Size

About 4 bytes per heat cell (120,000 cells ≈ 420 KB), written in about 0.1 s at logout.
