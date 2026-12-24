# Heatline

## 0.6.1

- The addon now shows up in its own category in the AddOn list, together with the author's other addons.

## 0.6.0

- **Explore:** a new page in the window shows every zone of the Explorer challenges (Explore Kalimdor, Explore Eastern Kingdoms) with how many of its areas you've discovered and which are still missing. **Guide** takes you to the missing areas of a zone one by one, nearest first; **Guide me round** does a whole continent. With Shortest Path Forever installed you get its arrow and route, across zones and with flights; without it, the game's own map waypoint. When an area is discovered, the guide moves on to the next by itself; **Skip** and **Stop** are always there.
- Missing areas show as marks on the zone map – click one to be guided there (can be switched off in the settings).
- `/heat explore` guides you round the zone you're in, `/heat explore kalimdor` or `/heat explore ek` round a continent, `/heat explore skip` and `/heat explore stop`.

## 0.5.2

- Smaller wording fixes in the English and German texts.

## 0.5.1

- Internal changes for our group's companion tools. Nothing changes for you in the game.

## 0.5.0

- Internal changes for our group's companion tools. Nothing changes for you in the game.

## 0.4.1

- Nothing new in the addon: 0.4.0 went out as 0.2.2 by mistake. From here on the numbers on
  CurseForge match this changelog again.

## 0.4.0

- Finished activities now also keep their zone names, map sizes and automatic name, and mark new records.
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
