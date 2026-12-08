"""Tests for the Heatline Discord bot (parser, posts, picture, upload).

    cd discord-bot && python -m pytest -q
"""
from __future__ import annotations

import asyncio
import io
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
BOTDIR = HERE.parent
REPO = BOTDIR.parent
TMP = tempfile.mkdtemp()
os.environ.update(DISCORD_TOKEN="x", GUILD_ID="1", UPLOAD_TOKEN="s3cret", DATA_DIR=TMP)
sys.path.insert(0, str(BOTDIR))

from activities import (  # noqa: E402
    as_list, char_from_path, clean_activity, distance, duration, finished_activities, speed,
)
from luadata import LuaParseError, parse_saved_variables  # noqa: E402
from render import render_route  # noqa: E402
from store import Store  # noqa: E402
import bot  # noqa: E402
import foreverline_format as flf  # noqa: E402

LUA = shutil.which("lua5.1") or shutil.which("lua")


# --------------------------------------------------------------------------
# The saved file
# --------------------------------------------------------------------------
SAMPLE = r'''
HeatlineDB = {
	["record"] = true,
	["alpha"] = 85,
	["palette"] = "ember",
}
HeatlineCharDB = {
	["activities"] = {
		{
			["id"] = 3,
			["name"] = "Quote \" back\\slash tab\t ä \228",
			["yards"] = 1093.6,
			["moving"] = 1.5e2,
			["neg"] = -0.25,
			["hex"] = 0x10,
			["empty"] = {
			},
			["segs"] = {
				{
					["map"] = 1437,
					["p"] = {
						0.1, -- [1]
						0.2, -- [2]
					},
				}, -- [1]
			},
			["share"] = { names = { [1437] = "Flusslande" }, auto = 'Abendausritt' },
		}, -- [1]
	},
	["gap"] = { [1] = "a", [3] = "c" },
	["nothing"] = nil,
	--[[ a long
	comment ]]
}
'''


def test_parse_sample():
    data = parse_saved_variables(SAMPLE)
    assert data["HeatlineDB"] == {"record": True, "alpha": 85, "palette": "ember"}
    db = data["HeatlineCharDB"]
    a = db["activities"][0]
    assert a["id"] == 3
    assert a["name"] == 'Quote " back\\slash tab\t ä ä'
    assert a["yards"] == pytest.approx(1093.6)
    assert a["moving"] == 150.0 and a["neg"] == -0.25 and a["hex"] == 16
    assert a["empty"] == {}
    assert a["segs"][0]["p"] == [0.1, 0.2]
    assert a["share"]["names"] == {1437: "Flusslande"} and a["share"]["auto"] == "Abendausritt"
    assert db["gap"] == {1: "a", 3: "c"} and as_list(db["gap"]) == ["a", "c"]
    assert "nothing" not in db


def test_parse_bom_and_errors():
    assert parse_saved_variables("\ufeffX = 1") == {"X": 1}
    with pytest.raises(LuaParseError):
        parse_saved_variables('X = { ["a"] = 1')
    with pytest.raises(LuaParseError):
        parse_saved_variables('X = "open')


@pytest.fixture(scope="module")
def saved_text():
    if not LUA:
        pytest.skip("no Lua 5.1 here")
    r = subprocess.run([LUA, "discord-bot/tests/make_saved.lua"], cwd=REPO, capture_output=True, text=True, check=True)
    return r.stdout


def test_real_addon_data(saved_text):
    """What the addon really saves (recorded with the fake game) reads back."""
    db = parse_saved_variables(saved_text)["HeatlineCharDB"]
    acts = finished_activities(db)
    assert [a["id"] for a in acts] == [1, 2], "finished ones, oldest first, not the one under way"
    first = clean_activity(acts[0])
    assert first["yards"] > 600 and first["modes"]["mount"] > 300 and first["modes"]["foot"] > 100
    assert first["names"][1] == "Testland" and first["sizes"][1] == [2000.0, 1000.0]
    assert "Testland" in first["auto"]
    assert first["records"] == ["yards", "moving"]
    assert [s["mode"] for s in first["segs"]] == ["foot", "mount", "mount"] or len(first["segs"]) >= 2
    second = clean_activity(acts[1])
    assert second["name"] == 'Mit "Zitat" und Ümläut\\Backslash'
    assert second["records"] == []
    assert db["info"]["name"] == "Tankenstein" and db["info"]["class"] == "WARRIOR"
    png = render_route(first)
    assert png and png[:8] == b"\x89PNG\r\n\x1a\n"


# --------------------------------------------------------------------------
# Texts and the picture
# --------------------------------------------------------------------------
def test_formatting():
    assert distance(1094, "de") == "1,0 km" and distance(1094, "en") == "1.0 km"
    assert distance(50) == "46 m"
    assert duration(3725) == "1 h 02 min" and duration(59) == "59 s"
    assert speed(1094, 3600, "de") == "1,0 km/h" and speed(10, 0) == "–"


def test_char_from_path():
    p = Path("C:/WoW/_retail_/WTF/Account/ALEX123/Forever/Tankenstein/SavedVariables/Heatline.lua")
    assert char_from_path(p) == {"name": "Tankenstein", "realm": "Forever", "account": "ALEX123"}


def test_clean_activity_is_defensive():
    a = clean_activity({"id": 5, "yards": "lots", "modes": {"foot": 10, "warp": 99, "swim": 0},
                        "zones": {"12": 30, "x": 1}, "segs": [{"map": 3, "p": [0.1, 0.1, 0.2]}, "junk"],
                        "share": {"sizes": {"3": [100, "x"]}}, "newRecord": {"yards": True}})
    assert a["yards"] == 0.0 and a["modes"] == {"foot": 10.0}
    assert a["zones"] == {12: 30.0} and a["segs"] == [] and a["sizes"] == {} and a["records"] == ["yards"]


def test_render_none_without_track():
    assert render_route(clean_activity({"id": 1, "zones": {1: 10}})) is None


def test_render_size():
    from PIL import Image
    png = render_route(bot.sample_activity("de"))
    im = Image.open(io.BytesIO(png))
    assert im.size == (1000, 560)


# --------------------------------------------------------------------------
# The bot
# --------------------------------------------------------------------------
def test_build_post():
    act = bot.sample_activity("de")
    p = bot.build_post({"name": "Tankenstein", "realm": "Forever", "class": "WARRIOR"}, act, "de")
    assert p["title"] == "Testtour in Testland"
    assert p["author"] == "Tankenstein – Forever" and p["color"] == bot.CLASS_COLORS["WARRIOR"]
    names = [f[0] for f in p["fields"]]
    assert names[:3] == ["Strecke", "Zeit in Bewegung", "Ø Tempo"] and "Fortbewegung" in names
    assert "🏆" in p["description"]
    assert p["image"][:4] == b"\x89PNG" and p["filename"].endswith(".png")
    en = bot.build_post({"name": "X"}, act, "en")
    assert en["fields"][0][0] == "Distance" and en["author"] == "X" and en["color"] == bot.ACCENT


def test_to_discord():
    p = bot.build_post({"name": "Tank", "realm": "Forever", "class": "MAGE"}, bot.sample_activity("de"), "de")
    embed, files = bot.to_discord(p)
    d = embed.to_dict()
    assert d["title"] == "Testtour in Testland" and d["color"] == bot.CLASS_COLORS["MAGE"]
    assert d["image"]["url"] == f"attachment://{p['filename']}" and files[0].filename == p["filename"]
    assert len(d["fields"]) >= 4 and d["author"]["name"] == "Tank – Forever"
    p["image"] = None
    embed, files = bot.to_discord(p)
    assert files == [] and "image" not in embed.to_dict()


def test_build_post_survives_a_broken_picture(monkeypatch):
    monkeypatch.setattr(bot, "render_route", lambda *a: 1 / 0)
    assert bot.build_post({"name": "X"}, bot.sample_activity(), "de")["image"] is None


def test_commands():
    cmds = {c.name for c in bot.group.commands}
    assert cmds == {"channel", "test", "status"}


# --------------------------------------------------------------------------
# The store
# --------------------------------------------------------------------------
def test_store(tmp_path):
    st = Store(tmp_path)
    acts = [{"id": i, "start": i * 10} for i in (1, 2, 3)]
    assert st.new_activities("A|R|C", acts) == [], "first upload only takes stock"
    assert st.new_activities("A|R|C", acts + [{"id": 4, "start": 40}]) == [{"id": 4, "start": 40}]
    st.mark_posted("A|R|C", {"id": 4, "start": 40})
    assert st.new_activities("A|R|C", acts + [{"id": 4, "start": 40}]) == []
    assert st.new_activities("A|R|D", acts, backfill=2) == acts[1:], "backfill: the newest ones"
    st.set("channel", 5)
    again = Store(tmp_path)
    assert again.get("channel") == 5 and again.get("posted") == 1 and again.characters() == ["A|R|C", "A|R|D"]


# --------------------------------------------------------------------------
# Upload, the way the PowerShell uploader sends it
# --------------------------------------------------------------------------
WIN_PATH = r"C:\Program Files (x86)\World of Warcraft\_retail_\WTF\Account\ALEX\Forever\Tankenstein\SavedVariables\Heatline.lua"


def _file(ids, extra=""):
    acts = ", ".join(
        f'{{ ["id"] = {i}, ["start"] = {i * 100}, ["stop"] = {i * 100 + 50}, ["yards"] = {i * 300}, ["moving"] = 60, '
        f'["zones"] = {{ [1] = {i * 300} }}, ["share"] = {{ ["names"] = {{ [1] = "Testland" }} }}, '
        f'["segs"] = {{ {{ ["map"] = 1, ["mode"] = "foot", ["p"] = {{ 0.1, 0.1, 0.2, 0.15, 0.3, 0.1 }} }} }} }}'
        for i in ids)
    return (f'\nHeatlineCharDB = {{\n\t["activities"] = {{ {acts} }},\n\t["info"] = {{ ["class"] = "WARRIOR", '
            f'["realm"] = "Forever", ["name"] = "Tankenstein" }},{extra}\n}}\n')


class FakeChannel:
    def __init__(self, fail=False):
        self.sent, self.fail, self.name = [], fail, "heatline"

    async def send(self, embed=None, files=None):
        if self.fail:
            import discord
            raise discord.HTTPException(type("R", (), {"status": 500, "reason": "x"})(), "boom")
        self.sent.append((embed, files))


def test_upload(monkeypatch, tmp_path):
    from aiohttp.test_utils import TestClient, TestServer
    monkeypatch.setattr(bot, "store", Store(tmp_path))
    channel = FakeChannel()
    state = {"channel": None}

    async def get_channel():
        return state["channel"]
    monkeypatch.setattr(bot, "get_channel", get_channel)

    async def run():
        client = TestClient(TestServer(bot.make_app()))
        await client.start_server()
        try:
            auth = {"Authorization": "Bearer s3cret"}
            url = "/upload?file=" + __import__("urllib.parse").parse.quote(WIN_PATH)

            async def up(text, headers=auth):
                r = await client.post(url, data=text.encode("utf-8"), headers=headers)
                return r.status, (await r.json()) if r.content_type == "application/json" else None

            assert (await client.get("/health")).status == 200
            assert (await up(_file([1]), {}))[0] == 401
            assert (await up(_file([1]), {"Authorization": "Bearer nope"}))[0] == 401
            assert (await up("HeatlineDB = { }"))[0] == 400, "the account file, not a character's"
            assert (await up("HeatlineCharDB = { broken"))[0] == 400

            status, res = await up(_file([1, 2]))
            assert status == 200 and res == {"character": "Tankenstein", "activities": 2, "posted": 0}, \
                "first upload only takes stock, works without a channel"
            status, res = await up(_file([1, 2, 3]))
            assert status == 409, "something new but no channel: the uploader tries again"
            state["channel"] = channel
            status, res = await up(_file([1, 2, 3, 4]))
            assert status == 200 and res["posted"] == 2 and len(channel.sent) == 2
            embed, files = channel.sent[0]
            d = embed.to_dict()
            assert d["author"]["name"] == "Tankenstein – Forever" and d["color"] == bot.CLASS_COLORS["WARRIOR"]
            assert files and files[0].filename.endswith(".png"), "with the route picture"
            status, res = await up(_file([1, 2, 3, 4]))
            assert res["posted"] == 0, "nothing twice"

            state["channel"] = FakeChannel(fail=True)
            status, res = await up(_file([1, 2, 3, 4, 5]))
            assert status == 502
            state["channel"] = channel
            status, res = await up(_file([1, 2, 3, 4, 5]))
            assert res["posted"] == 1, "a failed post comes next time"
        finally:
            await client.close()

    asyncio.run(run())


def test_upload_real_addon_file(monkeypatch, tmp_path, saved_text):
    """The file the real addon saves, sent like the uploader does."""
    char, acts = bot.read_upload(saved_text, WIN_PATH)
    assert char == {"name": "Tankenstein", "realm": "Forever", "account": "ALEX", "class": "WARRIOR"}
    assert [a["id"] for a in acts] == [1, 2]
    p = bot.build_post(char, acts[0], "de")
    assert p["image"] and "Testland" in p["title"]


# --------------------------------------------------------------------------
# foreverline.de export (docs/data-format.md)
# --------------------------------------------------------------------------
def test_foreverline_decoders():
    assert flf.decode_cells("5,1.3,y") == {5: 1, 6: 3, 40: 1}
    assert flf.decode_cells("") == {}
    assert flf.decode_track("1234,5000,1300,5100") == [(0.1234, 0.5), (0.13, 0.51)]
    assert flf.cell_center(251, 250, 125) == (1.5 / 250, 1.5 / 125)


def test_foreverline_export_from_the_addon():
    if not LUA:
        pytest.skip("no Lua 5.1 here")
    acc = subprocess.run([LUA, "discord-bot/tests/make_saved.lua", "account"], cwd=REPO,
                         capture_output=True, text=True, check=True).stdout
    chr_ = subprocess.run([LUA, "discord-bot/tests/make_saved.lua"], cwd=REPO,
                          capture_output=True, text=True, check=True).stdout
    fl = parse_saved_variables(acc)["HeatlineDB"]["foreverline"]
    char_db = parse_saved_variables(chr_)["HeatlineCharDB"]
    assert fl["format"] == 1 and len(fl["account"]) == 8 and fl["locale"] == "enUS"
    me = fl["chars"]["Tankenstein-Forever"]
    assert me["class"] == "WARRIOR" and me["total"]["yards"] > 0
    m = flf.by_id(me["maps"])[1]
    assert m["name"] == "Testland" and (m["w"], m["h"]) == (2000, 1000)
    cells = flf.decode_cells(m["cells"])
    grid = flf.by_id(char_db["maps"])[1]
    assert len(cells) == m["n"] == grid["n"]
    assert cells == flf.by_id(grid["cells"]), "same cells as in the game"
    acts = as_list(me["activities"])
    assert [a["id"] for a in acts] == [2, 1], "newest first, finished only"
    track = flf.decode_track(as_list(acts[1]["segs"])[0]["p"])
    first = char_db["activities"]
    first = [a for a in as_list(first) if a["id"] == 1][0]
    assert track[0] == pytest.approx((first["segs"][0]["p"][0], first["segs"][0]["p"][1]), abs=1e-4)
    assert acts[1]["records"]["yards"] is True
