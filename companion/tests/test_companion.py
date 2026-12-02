"""Tests for the Heatline companion (parser, posts, picture, bot HTTP, uploader).

    cd companion && python -m pytest -q
"""
from __future__ import annotations

import asyncio
import io
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
COMPANION = HERE.parent
REPO = COMPANION.parent
sys.path.insert(0, str(COMPANION))
sys.path.insert(0, str(COMPANION / "bot"))
sys.path.insert(0, str(COMPANION / "uploader"))

from heatline_companion.activities import (  # noqa: E402
    as_list, char_from_path, clean_activity, distance, duration, finished_activities, speed,
)
from heatline_companion.luaparse import LuaParseError, parse_saved_variables  # noqa: E402
from heatline_companion.render import render_route  # noqa: E402
import main as bot  # noqa: E402
import heatline_uploader as up  # noqa: E402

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
    r = subprocess.run([LUA, "companion/tests/make_saved.lua"], cwd=REPO, capture_output=True, text=True, check=True)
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
    assert p["author"] == "Tankenstein – Forever" and p["author_color"] == bot.CLASS_COLORS["WARRIOR"]
    names = [f[0] for f in p["fields"]]
    assert names[:3] == ["Strecke", "Zeit in Bewegung", "Ø Tempo"] and "Fortbewegung" in names
    assert "🏆" in p["description"]
    assert p["image"][:4] == b"\x89PNG" and p["filename"].endswith(".png")
    en = bot.build_post({"name": "X"}, act, "en")
    assert en["fields"][0][0] == "Distance" and en["author"] == "X"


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


def test_commands_build(monkeypatch, tmp_path):
    """The slash commands are made the way discord.py wants (no login)."""
    monkeypatch.setenv("DISCORD_TOKEN", "x")
    monkeypatch.setenv("UPLOAD_TOKEN", "y")
    monkeypatch.setenv("DATA_DIR", str(tmp_path))
    started = []
    monkeypatch.setattr(bot.asyncio, "run", lambda coro: (started.append(1), coro.close()))
    bot.run()
    assert started


def test_build_post_survives_a_broken_picture(monkeypatch):
    monkeypatch.setattr(bot, "render_route", lambda *a: 1 / 0)
    p = bot.build_post({"name": "X"}, bot.sample_activity(), "de")
    assert p["image"] is None


def _client(tmp_path, post):
    from aiohttp.test_utils import TestClient, TestServer
    store = bot.Store(tmp_path)
    app = bot.create_app(store, post, "s3cret")
    return store, TestClient(TestServer(app))


def test_http(tmp_path):
    calls = []

    async def post(char, act):
        calls.append((char, act))
        return 1

    async def run():
        store, client = _client(tmp_path, post)
        await client.start_server()
        try:
            body = {"char": {"name": "Tank", "realm": "Forever", "account": "A"},
                    "activity": {"id": 7, "start": 100, "stop": 200, "yards": 500, "moving": 60}}
            auth = {"Authorization": "Bearer s3cret"}
            assert (await client.get("/health")).status == 200
            assert (await client.post("/api/activity", json=body)).status == 401
            assert (await client.post("/api/activity", json=body, headers={"Authorization": "Bearer nope"})).status == 401
            r = await client.post("/api/activity", json=body, headers=auth)
            assert r.status == 409, "no channel yet"
            store.set_channel(1, 2)
            r = await client.post("/api/activity", json=body, headers=auth)
            assert r.status == 200 and (await r.json())["posted"] == 1
            r = await client.post("/api/activity", json=body, headers=auth)
            assert (await r.json()).get("duplicate"), "posted once only"
            assert len(calls) == 1 and calls[0][0]["name"] == "Tank" and calls[0][1]["yards"] == 500
            r = await client.post("/api/activity", data="not json", headers=auth)
            assert r.status == 400
            r = await client.post("/api/activity", json={"char": {}, "activity": {}}, headers=auth)
            assert r.status == 400
        finally:
            await client.close()

    asyncio.run(run())
    again = bot.Store(tmp_path)
    assert again.channels == {"1": 2} and len(again.data["sent"]) == 1, "kept on disk"


def test_http_post_fails(tmp_path):
    async def post(char, act):
        return 0

    async def run():
        store, client = _client(tmp_path, post)
        store.set_channel(1, 2)
        await client.start_server()
        try:
            body = {"char": {"name": "T"}, "activity": {"id": 1, "start": 1}}
            r = await client.post("/api/activity", json=body, headers={"Authorization": "Bearer s3cret"})
            assert r.status == 502
            assert not store.data["sent"], "not marked, the uploader tries again"
        finally:
            await client.close()

    asyncio.run(run())


# --------------------------------------------------------------------------
# The uploader
# --------------------------------------------------------------------------
def _wtf(tmp_path, text, char="Tankenstein"):
    folder = tmp_path / "WoW" / "_retail_" / "WTF" / "Account" / "ALEX" / "Forever" / char / "SavedVariables"
    folder.mkdir(parents=True, exist_ok=True)
    f = folder / "Heatline.lua"
    f.write_text(text, "utf-8")
    return f


def _db(ids):
    acts = ", ".join(f'{{ ["id"] = {i}, ["start"] = {i * 100}, ["stop"] = {i * 100 + 50}, ["yards"] = 100 }}'
                     for i in ids)
    return f'HeatlineCharDB = {{ ["activities"] = {{ {acts} }}, ["info"] = {{ ["class"] = "WARRIOR" }} }}'


def test_uploader(tmp_path):
    f = _wtf(tmp_path, _db([1, 2]))
    assert up.saved_files(str(tmp_path / "WoW")) == [f], "finds it under the version folder"
    sent = []
    answers = []

    def send(char, act):
        status = answers.pop(0) if answers else 200
        if status == 200:
            sent.append((char["name"], act["id"]))
        return status, ""

    u = up.Uploader({"backfill": 1}, tmp_path / "state.json", send=send)
    u.check([f])
    assert sent == [("Tankenstein", 2)], "first time: only the newest (backfill 1)"
    u.check([f])
    assert len(sent) == 1, "unchanged file: nothing"

    f.write_text(_db([1, 2, 3, 4]), "utf-8")
    os.utime(f, (1, 1))
    answers[:] = [200, 409]
    u.check([f])
    assert sent[-1] == ("Tankenstein", 3), "posted 3, then the bot said no channel"
    assert u.blocked_until > 0
    u.check([f])
    assert len(sent) == 2, "waits a minute after a refusal"
    u.blocked_until = 0
    u.check([f])
    assert sent[-1] == ("Tankenstein", 4), "tries again and catches up"

    # a new start remembers what was sent
    u2 = up.Uploader({"backfill": 5}, tmp_path / "state.json", send=send)
    u2.check([f])
    assert len(sent) == 3, "nothing twice"
    state = json.loads((tmp_path / "state.json").read_text("utf-8"))
    assert state["sent"]["ALEX|Forever|Tankenstein"] == ["1|100", "2|200", "3|300", "4|400"]


def test_uploader_second_character_and_bad_file(tmp_path):
    f1 = _wtf(tmp_path, _db([1]))
    f2 = _wtf(tmp_path, "HeatlineCharDB = { broken", char="Zweitchar")
    sent = []
    u = up.Uploader({"backfill": 0}, tmp_path / "s.json", send=lambda c, a: (sent.append(c) or 200, ""))
    u.check([f1, f2])
    assert sent == [], "backfill 0: history only noted"
    f1.write_text(_db([1, 2]), "utf-8")
    os.utime(f1, (5, 5))
    u.check([f1, f2])
    assert [c["name"] for c in sent] == ["Tankenstein"] and sent[0]["class"] == "WARRIOR"
    assert str(f2) not in u.mtimes, "broken file: tried again later"


def test_uploader_first_start_writes_config(tmp_path):
    cfg = tmp_path / "heatline_uploader.json"
    assert up.main(["--once", "--config", str(cfg)]) == 1
    assert json.loads(cfg.read_text("utf-8"))["bot_url"].startswith("http://")
