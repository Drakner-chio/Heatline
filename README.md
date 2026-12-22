# Heatline

**Your own heatmap for World of Warcraft: Forever** – everywhere your character has been, drawn on the world map. With activities and statistics.

**Deine persönliche Heatmap für World of Warcraft: Forever** – überall, wo dein Charakter unterwegs war, auf der Weltkarte. Mit Aktivitäten und Statistik.

![Heatline](media/icon-400.png)

## Features

- **Records by itself.** Once a second Heatline notes where you are. Standing still, loading screens, hearthstones and ports don't count; flight paths only if you want them to.
- **Heatmap on the world map.** The ways you take often glow hot, the ones you took once stay cool. Three colour schemes (Ember, Ice, Jade), opacity, map darkening and dot size are adjustable. Zoom in for more detail; continents show the heat of all their zones.
- **Activities.** Each outing becomes an activity with a name like *Evening ride in The Barrens*, distance, time moving and how far you went on foot, mounted, swimming or flying. Show its track on the map, rename it or delete it. A break of 10 minutes (adjustable) starts a new one.
- **Filters.** Show only a time range (30 days, 7 days, today), **days you pick in a calendar**, **activities you tick**, or one way of travel (on foot, mounted, swimming, flying) – on the window's *Heatmap* page or right on the world map.
- **By hand, if you like.** Start, stop and pause activities yourself (window, `/heat start|stop|pause` or key bindings), or turn off automatic activities altogether.
- **Discord (optional).** A self-hosted bot posts every finished activity with a route picture to a channel of your choice – setup in [discord-bot/README.md](discord-bot/README.md).
- **foreverline.de (coming).** Share a character's heatmap and activities with your group on foreverline.de through the Foreverline app – per character, switchable in the settings.
- **Explore.** See which areas of the Explorer challenges you're still missing, zone by zone, and get guided to them one by one – with Shortest Path Forever's arrow if you have it, else the game's map waypoint.
- **Statistics.** Total distance and time, records (longest activity, longest time, best day), the last 14 days as a chart, this week, and your top zones with how much of each you've explored.
- **Per character.** Every character has its own heatmap and statistics; the settings are shared.
- English and German.

## Use

- `/heat` – open the window
- `/heat start`, `/heat stop`, `/heat pause` – activities by hand
- `/heat explore` – guide me round this zone (`kalimdor` / `ek` for a continent, `skip`, `stop`)
- `/heat upload` – save now for the Discord uploader (reloads the interface)
- `/heat rec` – recording on/off
- `/heat map` – heatmap on/off
- `/heat stats` – totals in the chat
- The button at the bottom left of the world map: left-click heatmap on/off, right-click the window. Beside it the two filters (left-click next, right-click back).
- Key bindings: Key Bindings → AddOns → Heatline (start/stop, pause, heatmap, window).
- The minimap button: left-click the window, right-click heatmap on/off, drag to move.

## Notes

- In dungeons and raids the game doesn't tell addons where you are, so nothing is recorded there.
- The heatmap keeps everything, even when you delete an activity. *Clear this zone* and *Clear everything* (Settings) wipe it.

## Licence

MIT, see [LICENSE](LICENSE). Development notes: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
