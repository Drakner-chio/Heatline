"""Heatline Discord bot.

Takes finished activities from the Heatline uploader (HTTP, with a shared
token) and posts them with a route picture into the channel set with
`/heatline kanal`. Runs in Docker on the home server.

Environment:
    DISCORD_TOKEN   the bot's token (Discord Developer Portal)
    UPLOAD_TOKEN    shared secret the uploader sends (any long random text)
    PORT            HTTP port for the uploader (default 8787)
    DATA_DIR        where the channel settings are kept (default /data)
    HEATLINE_LANG   de (default) or en
"""
from __future__ import annotations

import asyncio
import hmac
import io
import json
import logging
import os
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import discord  # noqa: E402
from aiohttp import web  # noqa: E402
from discord import app_commands  # noqa: E402

from heatline_companion.activities import (  # noqa: E402
    MODE_EMOJI, T, clean_activity, distance, duration, safe_filename, speed, title,
)
from heatline_companion.render import render_route  # noqa: E402

log = logging.getLogger("heatline-bot")

ACCENT = 0xFF6A2B
CLASS_COLORS = {
    "WARRIOR": 0xC69B6D, "PALADIN": 0xF48CBA, "HUNTER": 0xAAD372, "ROGUE": 0xFFF468, "PRIEST": 0xFFFFFF,
    "DEATHKNIGHT": 0xC41E3A, "SHAMAN": 0x0070DD, "MAGE": 0x3FC7EB, "WARLOCK": 0x8788EE, "MONK": 0x00FF98,
    "DRUID": 0xFF7C0A, "DEMONHUNTER": 0xA330C9, "EVOKER": 0x33937F,
}
MAX_BODY = 4 * 1024 * 1024
KEEP_SENT = 5000


# --------------------------------------------------------------------------
# Settings and what has been posted
# --------------------------------------------------------------------------
class Store:
    def __init__(self, folder: Path):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.path = self.folder / "heatline-bot.json"
        self.data = {"channels": {}, "sent": []}
        if self.path.exists():
            try:
                self.data.update(json.loads(self.path.read_text("utf-8")))
            except (OSError, ValueError):
                log.warning("could not read %s, starting empty", self.path)
        self._sent = set(self.data.get("sent", []))

    def save(self):
        self.data["sent"] = list(self.data.get("sent", []))[-KEEP_SENT:]
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.data, indent=1), "utf-8")
        tmp.replace(self.path)

    @property
    def channels(self) -> dict:
        return self.data.setdefault("channels", {})

    def set_channel(self, guild_id: int, channel_id: int):
        self.channels[str(guild_id)] = channel_id
        self.save()

    def was_sent(self, key: str) -> bool:
        return key in self._sent

    def mark_sent(self, key: str):
        self._sent.add(key)
        self.data.setdefault("sent", []).append(key)
        self.save()


def activity_key(char: dict, act: dict) -> str:
    return f"{char.get('account', '')}|{char.get('realm', '')}|{char.get('name', '')}|{act.get('id')}|{act.get('start')}"


# --------------------------------------------------------------------------
# The post
# --------------------------------------------------------------------------
def build_post(char: dict, act: dict, lang: str | None = None) -> dict:
    """Everything for one Discord message, without Discord itself (testable):
    {"title", "description", "color", "author", "fields": [(name, value, inline)],
     "footer", "timestamp", "image": png bytes or None, "filename"}"""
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
    desc = [T("record_" + r, lang) for r in act.get("records", [])]
    name = char.get("name") or "?"
    realm = char.get("realm")
    image = None
    try:
        image = render_route(act, lang)
    except Exception:  # a broken picture must not stop the post
        log.exception("route picture failed")
    return {
        "title": title(act),
        "description": "\n".join(desc),
        "color": ACCENT,
        "author": f"{name} – {realm}" if realm else name,
        "author_color": CLASS_COLORS.get(str(char.get("class") or "").upper()),
        "fields": fields,
        "footer": "Heatline" + (f"  ·  {T('by_hand', lang)}" if act.get("manual") else ""),
        "timestamp": datetime.fromtimestamp(act["stop"] or time.time(), tz=timezone.utc),
        "image": image,
        "filename": safe_filename(f"heatline-{name}-{act['id']}") + ".png",
    }


def to_discord(p: dict):
    """The Discord embed and attachment for a post from build_post."""
    embed = discord.Embed(title=p["title"], description=p["description"] or None,
                          color=p["author_color"] or p["color"], timestamp=p["timestamp"])
    embed.set_author(name=p["author"])
    for name, value, inline in p["fields"]:
        embed.add_field(name=name, value=value, inline=inline)
    embed.set_footer(text=p["footer"])
    files = []
    if p["image"]:
        files.append(discord.File(io.BytesIO(p["image"]), filename=p["filename"]))
        embed.set_image(url=f"attachment://{p['filename']}")
    return embed, files


# --------------------------------------------------------------------------
# HTTP for the uploader
# --------------------------------------------------------------------------
def create_app(store: Store, post, upload_token: str) -> web.Application:
    """`post(char, act) -> int` sends to every channel set and returns how
    many it reached (a coroutine)."""

    async def health(_req):
        return web.json_response({"ok": True, "channels": len(store.channels)})

    async def activity(req: web.Request):
        auth = req.headers.get("Authorization", "")
        if not upload_token or not hmac.compare_digest(auth, f"Bearer {upload_token}"):
            return web.json_response({"error": "wrong token"}, status=401)
        try:
            body = await req.json()
            char = body.get("char") or {}
            act = clean_activity(body.get("activity") or {})
        except (ValueError, AttributeError, TypeError):
            return web.json_response({"error": "bad request"}, status=400)
        if not act["id"] or not isinstance(char, dict):
            return web.json_response({"error": "bad request"}, status=400)
        char = {k: str(char.get(k) or "")[:60] for k in ("name", "realm", "account", "class")}
        key = activity_key(char, act)
        if store.was_sent(key):
            return web.json_response({"ok": True, "duplicate": True})
        if not store.channels:
            return web.json_response({"error": "no channel set, use /heatline kanal"}, status=409)
        reached = await post(char, act)
        if reached == 0:
            return web.json_response({"error": "could not post"}, status=502)
        store.mark_sent(key)
        return web.json_response({"ok": True, "posted": reached})

    app = web.Application(client_max_size=MAX_BODY)
    app.router.add_get("/health", health)
    app.router.add_post("/api/activity", activity)
    return app


# --------------------------------------------------------------------------
# Discord
# --------------------------------------------------------------------------
def run():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    token = os.environ.get("DISCORD_TOKEN", "")
    upload_token = os.environ.get("UPLOAD_TOKEN", "")
    port = int(os.environ.get("PORT", "8787"))
    lang = os.environ.get("HEATLINE_LANG", "de")
    if not token or not upload_token:
        sys.exit("DISCORD_TOKEN and UPLOAD_TOKEN must be set")
    store = Store(Path(os.environ.get("DATA_DIR", "/data")))

    intents = discord.Intents.none()
    intents.guilds = True
    client = discord.Client(intents=intents)
    tree = app_commands.CommandTree(client)

    async def send(channel, char, act) -> bool:
        p = await asyncio.get_running_loop().run_in_executor(None, build_post, char, act, lang)
        embed, files = to_discord(p)
        try:
            await channel.send(embed=embed, files=files)
            return True
        except discord.HTTPException:
            log.exception("could not post to #%s", getattr(channel, "name", "?"))
            return False

    async def post(char, act) -> int:
        reached = 0
        for guild_id, channel_id in list(store.channels.items()):
            channel = client.get_channel(int(channel_id))
            if channel is None:
                try:
                    channel = await client.fetch_channel(int(channel_id))
                except discord.HTTPException:
                    log.warning("channel %s of server %s not found", channel_id, guild_id)
                    continue
            if await send(channel, char, act):
                reached += 1
        return reached

    group = app_commands.Group(name="heatline", description="Heatline: Aktivitäten in Discord",
                               default_permissions=discord.Permissions(manage_guild=True), guild_only=True)

    @group.command(name="kanal", description="In diesen Kanal posten")
    @app_commands.describe(kanal="Der Kanal für neue Aktivitäten")
    async def set_channel(interaction: discord.Interaction, kanal: discord.TextChannel):
        perms = kanal.permissions_for(interaction.guild.me)
        if not (perms.send_messages and perms.embed_links and perms.attach_files):
            await interaction.response.send_message(
                f"Mir fehlen in {kanal.mention} Rechte: Nachrichten senden, Links einbetten, Dateien anhängen.",
                ephemeral=True)
            return
        store.set_channel(interaction.guild_id, kanal.id)
        await interaction.response.send_message(f"Neue Aktivitäten kommen ab jetzt in {kanal.mention}.",
                                                ephemeral=True)

    @group.command(name="test", description="Eine Beispiel-Aktivität posten")
    async def test(interaction: discord.Interaction):
        cid = store.channels.get(str(interaction.guild_id))
        if not cid:
            await interaction.response.send_message("Erst einen Kanal festlegen: /heatline kanal", ephemeral=True)
            return
        await interaction.response.defer(ephemeral=True)
        ok = await send(client.get_channel(int(cid)) or await client.fetch_channel(int(cid)),
                        {"name": interaction.user.display_name, "realm": "Heatline"}, sample_activity(lang))
        await interaction.followup.send("Gepostet." if ok else "Posten hat nicht geklappt, siehe Log.",
                                        ephemeral=True)

    @group.command(name="status", description="Wohin gepostet wird")
    async def status(interaction: discord.Interaction):
        cid = store.channels.get(str(interaction.guild_id))
        text = f"Kanal: <#{cid}>" if cid else "Noch kein Kanal festgelegt: /heatline kanal"
        await interaction.response.send_message(
            f"{text}\nBisher gepostet: {len(store.data.get('sent', []))} Aktivitäten.", ephemeral=True)

    tree.add_command(group)

    @client.event
    async def on_ready():
        for guild in client.guilds:
            tree.copy_global_to(guild=guild)
            await tree.sync(guild=guild)
        log.info("logged in as %s on %d server(s)", client.user, len(client.guilds))

    @client.event
    async def on_guild_join(guild):
        tree.copy_global_to(guild=guild)
        await tree.sync(guild=guild)

    async def main():
        runner = web.AppRunner(create_app(store, post, upload_token))
        await runner.setup()
        await web.TCPSite(runner, "0.0.0.0", port).start()
        log.info("waiting for the uploader on port %d", port)
        async with client:
            await client.start(token)

    asyncio.run(main())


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


if __name__ == "__main__":
    run()
