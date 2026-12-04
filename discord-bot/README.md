# Heatline Discord bot

Posts every finished Heatline **activity** with a route picture into a Discord channel.

WoW addons can't reach the internet. So a small uploader on your PC sends the character's
`Heatline.lua` SavedVariables to the bot after every logout or `/reload` (the **Upload now**
button in Heatline). The bot posts the activities it hasn't seen yet.

```
WoW (Heatline) --SavedVariables--> uploader (Windows) --HTTP--> bot (Docker) --> Discord channel
```

## 1. Create the Discord app

1. <https://discord.com/developers/applications> → *New Application* (e.g. "Heatline"). As app icon,
   `assets/logo.png` fits.
2. *Bot* → *Reset Token* → copy it (that's `DISCORD_TOKEN`). No privileged intents needed.
3. *OAuth2 → URL Generator*: scopes `bot` + `applications.commands`, bot permissions
   **View Channels**, **Send Messages**, **Embed Links**, **Attach Files**. Open the URL and add the
   bot to your server.
4. Server ID: enable *Developer Mode* (User Settings → Advanced), right-click the server →
   *Copy Server ID* (that's `GUILD_ID`).

## 2. Run the bot (Docker, e.g. Unraid)

Image: `ghcr.io/drakner-chio/heatline-discord:latest` (built by GitHub Actions on every
change in `discord-bot/`; make the package public once under GitHub → Packages →
*heatline-discord* → *Package settings*, or log in to ghcr.io on the server).

| Setting | Value |
|---|---|
| Port | `8788` on the server (inside the container `8787`; the NameScore bot already uses 8787) |
| Volume | `/data` → e.g. `/mnt/user/appdata/heatline-discord` |
| `DISCORD_TOKEN` | bot token |
| `GUILD_ID` | server ID |
| `UPLOAD_TOKEN` | any long random secret, also goes into the uploader's `config.json` |
| `LANG_POSTS` | `de` (default) or `en` – language of the posts |
| `BACKFILL` | `0` – how many older activities to post on a character's first upload (0 = only new ones) |
| `ANNOUNCE_CHANNEL_ID` | optional; or use `/heatline channel` in the channel |

On Unraid: open the terminal (`>_` icon at the top right).

**Step A – once.** Replace the two placeholders first, then paste everything:

```bash
mkdir -p /mnt/user/appdata/heatline-discord
cat > /mnt/user/appdata/heatline-discord/bot.env <<EOF
DISCORD_TOKEN=PASTE_BOT_TOKEN_HERE
GUILD_ID=PASTE_SERVER_ID_HERE
UPLOAD_TOKEN=$(openssl rand -hex 24)
LANG_POSTS=de
EOF
cat /mnt/user/appdata/heatline-discord/bot.env
```

The last line shows the file; the `UPLOAD_TOKEN` goes into the uploader's `config.json`.
To change something later: `nano /mnt/user/appdata/heatline-discord/bot.env`, then step B.

**Step B – start, and the same for every update.** Copy as is:

```bash
docker pull ghcr.io/drakner-chio/heatline-discord:latest
docker rm -f heatline-discord 2>/dev/null
docker run -d --name heatline-discord --restart unless-stopped -p 8788:8787 \
  -v /mnt/user/appdata/heatline-discord:/data \
  --env-file /mnt/user/appdata/heatline-discord/bot.env \
  ghcr.io/drakner-chio/heatline-discord:latest
docker logs -f heatline-discord
```

The log should end with `logged in as Heatline#…`; leave it with Ctrl+C (the bot keeps
running). The container then also shows up in Unraid's *Docker* tab.

Then in Discord, in the channel the activities should go to: `/heatline channel`.

## 3. Uploader (Windows, on your PC)

Copy the `uploader` folder somewhere (e.g. `C:\HeatlineUploader`).

1. Copy `config.example.json` to `config.json` and fill in `server` (e.g.
   `http://192.168.178.10:8788` – note the port **8788**) and `token` (= `UPLOAD_TOKEN`). If WoW is
   not in `C:\Program Files (x86)\World of Warcraft`, set `wowFolder`, or put the full path(s) of
   `…\WTF\Account\<ACCOUNT>\<Realm>\<Character>\SavedVariables\Heatline.lua` into `savedVariables`.
2. Double-click **Test.cmd** – it uploads once and shows the result.
3. Double-click **Install.cmd** – the uploader now runs invisibly and starts with Windows.
   Log: `uploader.log` next to the script. **Uninstall.cmd** removes it again.

It only uses Windows PowerShell, nothing to install. It reads the files; the game and the
addon are not touched. Every character with Heatline is picked up by itself.

## 4. In the game

Heatline → *Settings* → *More* → **I use the Discord uploader**. The *Activities* page then
has **Upload now** (lit up when there are new finished activities); it does a `/reload`, so
the game saves the file and the post comes a few seconds later. Logging out works too.

## Commands

| Command | Who | What |
|---|---|---|
| `/heatline channel` | admins | Post new activities in this channel |
| `/heatline test` | admins | Post a made-up activity |
| `/heatline status` | everyone | Channel, characters, number of posts |

## The post

- Activity name, character – realm (embed in the class colour)
- Distance, time moving, average speed, ways of travel, zones
- 🏆 on a new record (longest activity, longest time)
- Route picture of the main zone: the track in Heatline's colours, start green, finish red, scale bar

## Good to know

- All finished activities are posted (ended by a break or stopped by hand), the one under way
  once it's finished. Nothing is posted twice; the first upload of a character only takes stock
  (see `BACKFILL`).
- With no channel set yet, the upload is refused and the uploader tries again every 15 seconds.
- Tests: `python -m pytest -q` (with `lua5.1` in the PATH they also record real addon data).
