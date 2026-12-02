"""Heatline uploader: watches Heatline's saved files in your WoW folder and
sends new finished activities to the Heatline bot, which posts them in
Discord. The game writes these files on logout and /reload ("Upload now"
in Heatline).

    heatline_uploader            keeps watching (Ctrl+C ends it)
    heatline_uploader --once     looks once and ends

Settings: heatline_uploader.json next to the program (made on first start).
"""
from __future__ import annotations

import argparse
import glob
import json
import logging
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

if getattr(sys, "frozen", False):          # the .exe
    HERE = Path(sys.executable).resolve().parent
else:
    HERE = Path(__file__).resolve().parent
    sys.path.insert(0, str(HERE.parent))

from heatline_companion.activities import char_from_path, finished_activities, title  # noqa: E402
from heatline_companion.luaparse import LuaParseError, parse_saved_variables  # noqa: E402

log = logging.getLogger("heatline-uploader")

DEFAULT_CONFIG = {
    "bot_url": "http://UNRAID-IP:8787",
    "token": "HIER-DEN-UPLOAD_TOKEN-EINTRAGEN",
    "wow_folder": "",
    "backfill": 0,
    "interval_seconds": 5,
}

WOW_GUESSES = [
    r"C:\Program Files (x86)\World of Warcraft",
    r"C:\Program Files\World of Warcraft",
    r"D:\World of Warcraft", r"D:\Games\World of Warcraft", r"E:\World of Warcraft",
    os.path.expanduser("~/Games/World of Warcraft"),
    "/Applications/World of Warcraft",
]


def load_json(path: Path, default):
    try:
        return json.loads(path.read_text("utf-8"))
    except (OSError, ValueError):
        return default


def save_json(path: Path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False), "utf-8")
    tmp.replace(path)


def saved_files(wow_folder: str) -> list[Path]:
    """Every Heatline.lua of every character, in every game version folder
    (_retail_, _classic_, … and WoW Forever's own)."""
    roots = [wow_folder] if wow_folder else [g for g in WOW_GUESSES if os.path.isdir(g)]
    found = []
    for root in roots:
        for pattern in ("WTF/Account/*/*/*/SavedVariables/Heatline.lua",
                        "*/WTF/Account/*/*/*/SavedVariables/Heatline.lua"):
            found += [Path(p) for p in glob.glob(os.path.join(root, pattern))]
    return sorted(set(found))


def activity_key(a: dict) -> str:
    return f"{a.get('id')}|{int(a.get('start') or 0)}"


class Uploader:
    def __init__(self, config: dict, state_path: Path, send=None):
        self.config = config
        self.state_path = state_path
        self.state = load_json(state_path, {"sent": {}})
        self.state.setdefault("sent", {})
        self.mtimes: dict[str, float] = {}
        self.send = send or self.http_send
        self.blocked_until = 0.0

    # -- talking to the bot ---------------------------------------------
    def http_send(self, char: dict, activity: dict) -> tuple[int, str]:
        url = self.config["bot_url"].rstrip("/") + "/api/activity"
        body = json.dumps({"char": char, "activity": activity}).encode("utf-8")
        req = urllib.request.Request(url, data=body, method="POST", headers={
            "Content-Type": "application/json", "Authorization": f"Bearer {self.config['token']}"})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.status, r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            return e.code, e.read().decode("utf-8", "replace")
        except (urllib.error.URLError, OSError) as e:
            return 0, str(e)

    # -- one look ---------------------------------------------------------
    def check(self, files: list[Path]) -> int:
        """Sends what's new; returns how many activities were posted."""
        if time.time() < self.blocked_until:
            return 0
        posted = 0
        for path in files:
            try:
                mtime = path.stat().st_mtime
            except OSError:
                continue
            if self.mtimes.get(str(path)) == mtime:
                continue
            ok, n = self.check_file(path)
            posted += n
            if ok:
                self.mtimes[str(path)] = mtime     # otherwise: try again next time
        return posted

    def check_file(self, path: Path) -> tuple[bool, int]:
        try:
            data = parse_saved_variables(path.read_text("utf-8", errors="replace"))
        except (OSError, LuaParseError) as e:
            log.warning("kann %s nicht lesen: %s", path, e)
            return False, 0
        db = data.get("HeatlineCharDB")
        if not isinstance(db, dict):
            return True, 0
        char = char_from_path(path)
        info = db.get("info") if isinstance(db.get("info"), dict) else {}
        char["class"] = info.get("class") or ""
        if isinstance(info.get("name"), str):
            char["name"] = info["name"]
        if isinstance(info.get("realm"), str):
            char["realm"] = info["realm"]
        ckey = f"{char['account']}|{char['realm']}|{char['name']}"
        acts = finished_activities(db)
        sent = self.state["sent"]
        if ckey not in sent:
            # first time: don't post the whole history, only the newest `backfill`
            keep = int(self.config.get("backfill") or 0)
            old = acts[:-keep] if keep > 0 else acts
            sent[ckey] = [activity_key(a) for a in old]
            save_json(self.state_path, self.state)
            log.info("%s: %d frühere Aktivitäten vorgemerkt, ab jetzt werden neue gepostet", char["name"], len(old))
        done = set(sent[ckey])
        posted = 0
        for a in acts:
            k = activity_key(a)
            if k in done:
                continue
            status, text = self.send(char, a)
            if status == 200:
                sent[ckey].append(k)
                sent[ckey] = sent[ckey][-2000:]
                save_json(self.state_path, self.state)
                posted += 1
                log.info("gepostet: %s (%s)", title({"name": a.get("name"), "auto": (a.get("share") or {}).get("auto")}),
                         char["name"])
                continue
            if status == 401:
                log.error("der Bot lehnt den Token ab: \"token\" in heatline_uploader.json prüfen")
            elif status == 409:
                log.error("der Bot hat noch keinen Kanal: in Discord /heatline kanal")
            elif status == 0:
                log.warning("Bot nicht erreichbar (%s), neuer Versuch in einer Minute", text)
            else:
                log.warning("Bot antwortet %s: %s", status, text[:200])
            self.blocked_until = time.time() + 60
            return False, posted
        return True, posted


def main(argv=None):
    ap = argparse.ArgumentParser(description="Heatline uploader")
    ap.add_argument("--once", action="store_true", help="look once and end")
    ap.add_argument("--config", default=str(HERE / "heatline_uploader.json"))
    args = ap.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(asctime)s  %(message)s", datefmt="%H:%M:%S",
                        handlers=[logging.StreamHandler(),
                                  logging.FileHandler(HERE / "heatline_uploader.log", encoding="utf-8")])
    cfg_path = Path(args.config)
    if not cfg_path.exists():
        save_json(cfg_path, DEFAULT_CONFIG)
        log.info("%s angelegt: bot_url und token eintragen, dann neu starten", cfg_path)
        return 1
    config = {**DEFAULT_CONFIG, **load_json(cfg_path, {})}
    if "UNRAID-IP" in config["bot_url"] or "HIER" in config["token"]:
        log.error("erst bot_url und token in %s eintragen", cfg_path)
        return 1
    up = Uploader(config, cfg_path.with_name("heatline_uploader_state.json"))
    files = saved_files(config.get("wow_folder", ""))
    if not files:
        log.error("keine Heatline-Dateien gefunden; \"wow_folder\" setzen (der Ordner, in dem WTF liegt, z. B. "
                  "C:\\Program Files (x86)\\World of Warcraft\\_retail_)")
        return 1
    for f in files:
        log.info("beobachte %s", f)
    while True:
        up.check(files)
        if args.once:
            return 0
        time.sleep(max(1, int(config.get("interval_seconds") or 5)))
        files = saved_files(config.get("wow_folder", "")) or files


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        pass
