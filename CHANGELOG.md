# Heatline

## 0.5.1

- **foreverline.de is live:** with the Foreverline app, the characters you share go up to foreverline.de/heatline (heatmap of every zone, totals, days, the activities of the last 30 days). The settings now say so; *Share this character on foreverline.de* still switches it off per character.

## 0.5.0

- **foreverline.de:** Heatline now writes what a character shares into the account-wide saved file on every logout and `/reload`, ready for the coming Foreverline app: the heatmap of every zone, totals, distance per day and the activities of the last 30 days with their tracks. New in *Settings*: **Share this character on foreverline.de** (per character, on by default). Nothing leaves your PC until the Foreverline app is out. Format for developers: `docs/data-format.md`.

## 0.4.1

- Nothing new in the addon: 0.4.0 went out as 0.2.2 by mistake. From here on the numbers on
  CurseForge match this changelog again.

## 0.4.0

- **Discord:** with the Heatline Discord bot and uploader (self-hosted, see `discord-bot/README.md` on GitHub) every finished activity is posted to a Discord channel, with a route picture. New setting *I use the Discord uploader*: shows **Upload now** on the Activities page (and `/heat upload`), which reloads the interface so the game saves Heatline's file right away.
- Finished activities now also keep their zone names, map sizes and automatic name, and mark new records – what the Discord post needs.
- *Clear everything* keeps who the character is.

## 0.3.0

- **Choose what the heatmap shows:** two new time ranges, *Chosen days* and *Chosen activities*.
  - **Chosen days:** a calendar in the window (new page *Heatmap*). Days you were out glow by distance; click a day to choose it, shift-click to choose every day up to there; quick buttons for this week, the whole month and clearing.
  - **Chosen activities:** a box on every activity in the list – tick the ones the heatmap should show.
- The filters (time range, way of travel) moved from the settings to the new *Heatmap* page; the buttons on the world map go through the new ranges too.
- Fix: after a loading screen, a port within the same zone could count as distance.
- Fix: macros that set raid target markers (`/tm`) and other secure slash commands could be blocked with "Heatline tried to call the protected function SetRaidTarget()". Heatline no longer touches the game's own `SlashCmdList` and `StaticPopupDialogs`.

## 0.2.0

- **Heatmap filters:** time range (all time, 30 days, 7 days, today) and way of travel (on foot, mounted, swimming, flying). Two buttons beside the heatmap button on the world map (left-click next, right-click back), and in the settings. Filtering by way of travel over all time uses what's recorded from this version on; time ranges work with your saved activities.
- **Activities by hand:** start, stop and pause in the window (Activities), with `/heat start`, `/heat stop`, `/heat pause`, or key bindings (Key Bindings → AddOns → Heatline). Activities started by hand only end by hand; paused ones don't end by themselves. While paused, the activity takes in nothing; the heatmap and statistics go on.
- New setting: start and end activities by themselves (on by default). Off: activities only by hand.

## 0.1.0

First version.

- Records where you go, once a second (no standing still, ports or loading screens; flight paths optional).
- Heatmap on the world map: three colour schemes, opacity, map darkening, dot size; continents show their zones' heat.
- Activities with automatic names, distance, time and ways of travel; track on the map, rename, delete.
- Statistics: totals, records, the last 14 days, this week, top zones with how much you've explored.
- Per character. English and German.
- Smooth heat lines: each dot sits at the middle of the cells it stands for, softer and wider dots.
- Records count the activity under way.
