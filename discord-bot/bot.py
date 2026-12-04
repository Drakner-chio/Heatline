"""Heatline Discord bot: posts every finished Heatline activity with a route
picture into a Discord channel.

The game can't talk to the internet, so the uploader on the player's PC sends
the character's Heatline.lua SavedVariables to /upload after each logout or
/reload ("Upload now" in Heatline).
"""
from __future__ import annotations

import asyncio
import io
import logging
import os
import time
from datetime import datetime, timezone

import discord
from aiohttp import web
from discord import app_commands

from activities import (
    MODE_EMOJI, T, char_from_path, clean_activity, distance, duration, finished_activities, safe_filename,
    speed, title,
)
from luadata import LuaParseError, parse_saved_variables
from render import render_route
from store import Store

log = logging.getLogger("heatline")

TOKEN = os.environ.get("DISCORD_TOKEN", "")
GUILD_ID = int(os.environ.get("GUILD_ID", "0") or 0)
UPLOAD_TOKEN = os.environ.get("UPLOAD_TOKEN", "")
LANG = os.environ.get("LANG_POSTS", "de")
BACKFILL = int(os.environ.get("BACKFILL", "0"))       # first upload of a character: post this many older ones
PORT = int(os.environ.get("PORT", "8787"))
DATA_DIR = os.environ.get("DATA_DIR", "/data")
MAX_UPLOAD = 64 * 1024 * 1024                          # Heatline.lua holds the heat grids too

ACCENT = 0xFF6A2B
CLASS_COLORS = {
    "WARRIOR": 0xC69B6D, "PALADIN": 0xF48CBA, "HUNTER": 0xAAD372, "ROGUE": 0xFFF468, "PRIEST": 0xFFFFFF,
    "DEATHKNIGHT": 0xC41E3A, "SHAMAN": 0x0070DD, "MAGE": 0x3FC7EB, "WARLOCK": 0x8788EE, "MONK": 0x00FF98,
    "DRUID": 0xFF7C0A, "DEMONHUNTER": 0xA330C9, "EVOKER": 0x33937F,
}

TEXT = {
    "de": {
        "channel_set": "Neue Aktivitäten werden jetzt in {channel} gepostet.",
        "missing_perms": "Mir fehlen in {channel} Rechte: Nachrichten senden, Links einbetten, Dateien anhängen.",
        "no_channel": "Noch kein Kanal: schreib `/heatline channel` in dem Kanal, in den gepostet werden soll.",
        "posted": "Gepostet.",
        "failed": "Posten hat nicht geklappt, siehe Log.",
        "status": "Kanal: {channel}\nCharaktere: {chars}\nBisher gepostet: {n} Aktivitäten",
        "none": "–",
    },
    "en": {
        "channel_set": "New activities are posted in {channel} from now on.",
        "missing_perms": "I'm missing permissions in {channel}: Send Messages, Embed Links, Attach Files.",
        "no_channel": "No channel yet: type `/heatline channel` in the channel to post in.",
        "posted": "Posted.",
        "failed": "Posting didn't work, see the log.",
        "status": "Channel: {channel}\nCharacters: {chars}\nPosted so far: {n} activities",
        "none": "–",
    },
}
TX = TEXT.get(LANG, TEXT["en"])

store = Store(DATA_DIR)


# ---------------------------------------------------------------- the post
def build_post(char: dict, act: dict, lang: str | None = None) -> dict:
    """Everything for one Discord message, without Discord itself (testable)."""
    fields = [
        (T("distance", lang), distance(act["yards"], lang), True),
        (T("moving", lang), duration(act["moving"], lang), True),
        (T("speed", lang), speed(act["yards"], act["moving"], lang), True),
    ]
    modes = sorted(((m, y) for m, y in act["modes"].items() if y >= 1), key=lambda kv: -kv[1])
    if modes:
        fields.append((T("travel", lang),
                       "  ·  ".join(f"{MODE_EMOJI.get(m, '')} {T(m, lang)} {distance(y, lang)}" for m, y in modes),
                       False))
    zones = sorted(act["zones"].items(), key=lambda kv: -kv[1])
    if zones:
        names = [act["names"].get(m) or T("unknown_zone", lang) for m, _ in zones[:5]]
        text = ", ".join(names)
        if len(zones) > 5:
            text += "  " + T("more_zones", lang).format(n=len(zones) - 5)
        fields.append((T("zones", lang), text, False))
    name = char.get("name") or "?"
    realm = char.get("realm")
    image = None
    try:
        image = render_route(act, lang)
    except Exception:  # a broken picture must not stop the post
        log.exception("route picture failed")
    return {
        "title": title(act),
        "description": "\n".join(T("record_" + r, lang) for r in act.get("records", [])),
        "color": CLASS_COLORS.get(str(char.get("class") or "").upper(), ACCENT),
        "author": f"{name} – {realm}" if realm else name,
        "fields": fields,
        "footer": "Heatline" + (f"  ·  {T('by_hand', lang)}" if act.get("manual") else ""),
        "timestamp": datetime.fromtimestamp(act["stop"] or time.time(), tz=timezone.utc),
        "image": image,
        "filename": safe_filename(f"heatline-{name}-{act['id']}") + ".png",
    }


def to_discord(p: dict):
    """The Discord embed and attachment for a post from build_post."""
    embed = discord.Embed(title=p["title"], description=p["description"] or None, color=p["color"],
                          timestamp=p["timestamp"])
    embed.set_author(name=p["author"])
    for name, value, inline in p["fields"]:
        embed.add_field(name=name, value=value, inline=inline)
    embed.set_footer(text=p["footer"])
    files = []
    if p["image"]:
        files.append(discord.File(io.BytesIO(p["image"]), filename=p["filename"]))
        embed.set_image(url=f"attachment://{p['filename']}")
    return embed, files


def read_upload(text: str, path: str) -> tuple[dict, list[dict]]:
    """The character and its finished activities (oldest first) from an
    uploaded Heatline.lua."""
    db = parse_saved_variables(text).get("HeatlineCharDB")
    if not isinstance(db, dict):
        raise LuaParseError("no HeatlineCharDB in the file (is it the character's Heatline.lua?)")
    char = char_from_path(path.replace("\\", "/")) if path else {"name": "", "realm": "", "account": ""}
    info = db.get("info") if isinstance(db.get("info"), dict) else {}
    for k in ("name", "realm", "class"):
        if isinstance(info.get(k), str) and info[k]:
            char[k] = info[k]
    char = {k: str(char.get(k) or "")[:60] for k in ("name", "realm", "account", "class")}
    return char, [clean_activity(a) for a in finished_activities(db)]


def char_key(char: dict) -> str:
    return f"{char['account']}|{char['realm']}|{char['name']}"


def sample_activity(lang: str | None = None) -> dict:
    """A made-up ride for /heatline test."""
    import math
    pts = []
    for i in range(140):
        t = i / 139 * 2 * math.pi * 0.93
        pts += [0.5 + 0.07 * math.cos(t) + 0.012 * math.sin(4 * t), 0.5 + 0.09 * math.sin(t)]
    now = int(time.time())
    return clean_activity({
        "id": 1, "start": now - 1500, "stop": now, "yards": 8600, "moving": 1320,
        "modes": {"mount": 8300, "foot": 300}, "zones": {1: 8600},
        "share": {"names": {1: "Testland"}, "sizes": {1: [3000, 2000]}, "auto": T("test_title", lang)},
        "newRecord": {"yards": True},
        "segs": [{"map": 1, "mode": "mount", "p": pts}],
    })


# ---------------------------------------------------------------- discord
intents = discord.Intents.none()
intents.guilds = True
client = discord.Client(intents=intents)
tree = app_commands.CommandTree(client)
group = app_commands.Group(name="heatline", description="Heatline activities in Discord")


async def get_channel():
    channel_id = store.get("channel") or os.environ.get("ANNOUNCE_CHANNEL_ID")
    if not channel_id:
        return None
    channel = client.get_channel(int(channel_id))
    if channel is None:
        try:
            channel = await client.fetch_channel(int(channel_id))
        except discord.HTTPException:
            log.warning("channel %s not found", channel_id)
            return None
    return channel


async def send(channel, char: dict, act: dict) -> bool:
    p = await asyncio.get_running_loop().run_in_executor(None, build_post, char, act, LANG)
    embed, files = to_discord(p)
    try:
        await channel.send(embed=embed, files=files)
        return True
    except discord.HTTPException:
        log.exception("could not post to #%s", getattr(channel, "name", "?"))
        return False


# ---------------------------------------------------------------- upload
async def handle_upload(request: web.Request):
    if not UPLOAD_TOKEN or request.headers.get("Authorization") != f"Bearer {UPLOAD_TOKEN}":
        return web.json_response({"error": "unauthorized"}, status=401)
    path = request.query.get("file", "")
    try:
        text = (await request.read()).decode("utf-8", errors="replace")
        char, acts = await asyncio.get_running_loop().run_in_executor(None, read_upload, text, path)
    except (LuaParseError, ValueError) as e:
        return web.json_response({"error": str(e)}, status=400)
    key = char_key(char)
    new = store.new_activities(key, acts, BACKFILL)
    posted = 0
    if new:
        channel = await get_channel()
        if channel is None:
            return web.json_response({"error": "no channel set: /heatline channel"}, status=409)
        for a in new:
            if not await send(channel, char, a):
                return web.json_response({"error": "could not post", "posted": posted}, status=502)
            store.mark_posted(key, a)
            posted += 1
            log.info("posted %s (%s)", title(a), char["name"])
    return web.json_response({"character": char["name"], "activities": len(acts), "posted": posted})


async def handle_health(_request):
    return web.Response(text="ok")


def make_app() -> web.Application:
    app = web.Application(client_max_size=MAX_UPLOAD)
    app.router.add_post("/upload", handle_upload)
    app.router.add_get("/health", handle_health)
    return app


# ---------------------------------------------------------------- commands
@group.command(name="channel", description="Admin: post new activities in this channel")
@app_commands.default_permissions(manage_guild=True)
async def cmd_channel(inter: discord.Interaction):
    perms = inter.channel.permissions_for(inter.guild.me)
    if not (perms.send_messages and perms.embed_links and perms.attach_files):
        await inter.response.send_message(TX["missing_perms"].format(channel=inter.channel.mention), ephemeral=True)
        return
    store.set("channel", inter.channel.id)
    await inter.response.send_message(TX["channel_set"].format(channel=inter.channel.mention), ephemeral=True)


@group.command(name="test", description="Admin: post a made-up activity")
@app_commands.default_permissions(manage_guild=True)
async def cmd_test(inter: discord.Interaction):
    channel = await get_channel()
    if channel is None:
        await inter.response.send_message(TX["no_channel"], ephemeral=True)
        return
    await inter.response.defer(ephemeral=True)
    ok = await send(channel, {"name": inter.user.display_name, "realm": "Heatline"}, sample_activity(LANG))
    await inter.followup.send(TX["posted"] if ok else TX["failed"], ephemeral=True)


@group.command(name="status", description="Where activities are posted")
async def cmd_status(inter: discord.Interaction):
    cid = store.get("channel") or os.environ.get("ANNOUNCE_CHANNEL_ID")
    chars = ", ".join(k.split("|")[2] for k in store.characters()) or TX["none"]
    await inter.response.send_message(
        TX["status"].format(channel=f"<#{cid}>" if cid else TX["none"], chars=chars, n=store.get("posted", 0)),
        ephemeral=True)


tree.add_command(group)


# ---------------------------------------------------------------- start
@client.event
async def setup_hook():
    guild = discord.Object(id=GUILD_ID)
    tree.copy_global_to(guild=guild)
    await tree.sync(guild=guild)
    runner = web.AppRunner(make_app())
    await runner.setup()
    await web.TCPSite(runner, "0.0.0.0", PORT).start()
    log.info("upload server on port %d", PORT)


@client.event
async def on_ready():
    log.info("logged in as %s", client.user)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    if not TOKEN or not GUILD_ID or not UPLOAD_TOKEN:
        raise SystemExit("DISCORD_TOKEN, GUILD_ID and UPLOAD_TOKEN must be set")
    client.run(TOKEN, log_handler=None)
