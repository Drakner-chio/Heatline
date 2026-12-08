![Heatline – everywhere you've been, glowing](https://raw.githubusercontent.com/Drakner-chio/Heatline/main/docs/images/heatline-1.jpg)

## Your own heatmap

**Heatline** quietly records where your character goes and draws it on the world map. The roads you ride every day glow hot, the corner you found once stays a faint ember – and after a few evenings you see your own Azeroth take shape.

- **Records by itself:** once a second, in the background – nothing to start or stop
- **Only real movement counts:** standing still, hearthstones, portals and loading screens don't; flight paths only if you want them to
- **Zoom in for detail:** the closer you zoom, the finer the heatmap; continents show the heat of all their zones
- **Per character:** every character gets its own map and statistics

Made for **World of Warcraft: Forever**.

![Every outing, logged](https://raw.githubusercontent.com/Drakner-chio/Heatline/main/docs/images/heatline-2.jpg)

## Every outing, logged

Each trip becomes an **activity** with a name like *Evening ride in The Barrens*:

- **Distance and time moving**, and how far you went on foot, mounted, swimming or flying
- **Track on the map:** one click shows the route with its start and finish
- **Rename or delete** any activity – the heatmap keeps it either way
- **Start, stop and pause by hand** if you like – in the window, with `/heat start|stop|pause` or key bindings – or let activities start and end by themselves
- A break of 10 minutes (adjustable) starts a new automatic activity; a `/reload` keeps the current one going

![Your numbers, like a training log](https://raw.githubusercontent.com/Drakner-chio/Heatline/main/docs/images/heatline-3.jpg)

## Your numbers, like a training log

- **Totals:** distance and time moving, split by how you travelled
- **Records:** longest activity, longest time, best day
- **Last 14 days** as a chart, and your distance **this week**
- **Top zones** with how much of each you've explored

![Ember, Ice or Jade](https://raw.githubusercontent.com/Drakner-chio/Heatline/main/docs/images/heatline-4.jpg)

## Make it yours

- **Choose what it shows:** all time, 30 days, 7 days, today, **days you pick in a calendar** or **activities you tick** – and on foot, mounted, swimming or flying
- Three colour schemes: **Ember**, **Ice** and **Jade**
- Opacity, dot size and how much to **darken the map** underneath
- A button on the world map (left-click heatmap on/off, right-click the window) and a minimap button
- English and German

## Commands

- `/heat` – open the window
- `/heat start`, `/heat stop`, `/heat pause` – activities by hand
- `/heat rec` – recording on/off
- `/heat map` – heatmap on/off
- `/heat stats` – totals in the chat
- `/heat upload` – save now (for the optional Discord bot, reloads the interface)

## Good to know

- In dungeons and raids the game doesn't tell addons where you are, so nothing is recorded there.
- *Clear this zone* and *Clear everything* in the settings wipe the heatmap.
- Optional: a self-hosted **Discord bot** posts every finished activity with its route picture – setup on GitHub.

*The images are illustrations in Heatline's look, not in-game screenshots.*

Source and issues: [github.com/Drakner-chio/Heatline](https://github.com/Drakner-chio/Heatline) · MIT licence
