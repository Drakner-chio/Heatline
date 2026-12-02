"""Heatline's activities out of its saved data, and the texts for Discord.
Standard library only (the uploader uses it too)."""
from __future__ import annotations

import os
import re
from pathlib import Path

__all__ = [
    "as_list", "char_from_path", "finished_activities", "clean_activity",
    "distance", "duration", "speed", "T", "MODES",
]

MODES = ["foot", "mount", "swim", "fly", "taxi"]


def as_list(v) -> list:
    """Lua arrays come back as lists; empty ones as {} and gappy ones as dicts."""
    if isinstance(v, list):
        return v
    if isinstance(v, dict):
        keys = sorted(k for k in v if isinstance(k, int))
        return [v[k] for k in keys]
    return []


def char_from_path(path) -> dict:
    """WTF/Account/<ACCOUNT>/<Realm>/<Character>/SavedVariables/Heatline.lua"""
    parts = Path(path).parts
    try:
        i = len(parts) - 1 - [p.lower() for p in reversed(parts)].index("savedvariables")
        return {"name": parts[i - 1], "realm": parts[i - 2], "account": parts[i - 3]}
    except (ValueError, IndexError):
        return {"name": Path(path).stem, "realm": "", "account": ""}


def _num(v, default=0.0) -> float:
    return float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else default


def _keyed(d) -> dict:
    """{mapID: value} with int keys (Lua keys can come back as int or str)."""
    out = {}
    if isinstance(d, list):
        d = {i + 1: v for i, v in enumerate(d)}
    for k, v in (d or {}).items():
        try:
            out[int(k)] = v
        except (TypeError, ValueError):
            continue
    return out


MAX_POINTS = 20000


def clean_activity(a: dict) -> dict:
    """Only the fields Discord needs, with sane types and sizes."""
    share = a.get("share") if isinstance(a.get("share"), dict) else {}
    segs, total = [], 0
    for seg in as_list(a.get("segs")):
        if not isinstance(seg, dict):
            continue
        pts = [float(x) for x in as_list(seg.get("p")) if isinstance(x, (int, float))]
        pts = pts[: len(pts) // 2 * 2]
        if len(pts) < 4 or total + len(pts) > MAX_POINTS:
            continue
        total += len(pts)
        segs.append({"map": int(_num(seg.get("map"))), "mode": str(seg.get("mode") or ""), "p": pts})
    sizes = {}
    for k, v in _keyed(share.get("sizes")).items():
        wh = as_list(v)
        if len(wh) >= 2 and all(isinstance(x, (int, float)) for x in wh[:2]):
            sizes[k] = [float(wh[0]), float(wh[1])]
    rec = a.get("newRecord") if isinstance(a.get("newRecord"), dict) else {}
    return {
        "id": int(_num(a.get("id"))),
        "name": a.get("name") if isinstance(a.get("name"), str) else None,
        "auto": share.get("auto") if isinstance(share.get("auto"), str) else None,
        "start": int(_num(a.get("start"))),
        "stop": int(_num(a.get("stop"), _num(a.get("start")))),
        "yards": _num(a.get("yards")),
        "moving": _num(a.get("moving")),
        "manual": bool(a.get("manual")),
        "modes": {m: _num(v) for m, v in (a.get("modes") or {}).items() if m in MODES and _num(v) > 0}
        if isinstance(a.get("modes"), dict) else {},
        "zones": {k: _num(v) for k, v in _keyed(a.get("zones")).items() if _num(v) > 0},
        "names": {k: str(v) for k, v in _keyed(share.get("names")).items() if isinstance(v, str)},
        "sizes": sizes,
        "records": [r for r in ("yards", "moving") if rec.get(r)],
        "segs": segs,
    }


def finished_activities(char_db: dict) -> list[dict]:
    """The finished activities of a HeatlineCharDB, oldest first."""
    acts = [a for a in as_list((char_db or {}).get("activities")) if isinstance(a, dict) and "id" in a]
    acts.sort(key=lambda a: (_num(a.get("stop")), _num(a.get("id"))))
    return acts


# --------------------------------------------------------------------------
# Texts
# --------------------------------------------------------------------------
LANG = os.environ.get("HEATLINE_LANG", "de")

TEXTS = {
    "de": {
        "distance": "Strecke", "moving": "Zeit in Bewegung", "speed": "Ø Tempo", "travel": "Fortbewegung",
        "zones": "Zonen", "record_yards": "🏆 Neue längste Aktivität!", "record_moving": "🏆 Neue längste Dauer!",
        "foot": "zu Fuß", "mount": "Reittier", "swim": "schwimmend", "fly": "fliegend", "taxi": "Flugrouten",
        "more_zones": "+ {n} weitere", "test_title": "Testtour in Testland", "by_hand": "von Hand gestartet",
        "unknown_zone": "Unbekannte Zone",
    },
    "en": {
        "distance": "Distance", "moving": "Time moving", "speed": "Avg. speed", "travel": "Travel",
        "zones": "Zones", "record_yards": "🏆 New longest activity!", "record_moving": "🏆 New longest time!",
        "foot": "on foot", "mount": "mounted", "swim": "swimming", "fly": "flying", "taxi": "flight paths",
        "more_zones": "+ {n} more", "test_title": "Test ride in Testland", "by_hand": "started by hand",
        "unknown_zone": "Unknown zone",
    },
}
MODE_EMOJI = {"foot": "🥾", "mount": "🐎", "swim": "🏊", "fly": "🦅", "taxi": "🪽"}


def T(key: str, lang: str | None = None) -> str:
    lang = lang or LANG
    return TEXTS.get(lang, TEXTS["en"]).get(key, TEXTS["en"].get(key, key))


def _dec(fmt: str, v: float, lang: str | None) -> str:
    s = fmt % v
    return s.replace(".", ",") if (lang or LANG) == "de" else s


def distance(yards: float, lang: str | None = None) -> str:
    m = (yards or 0) * 0.9144
    if m >= 100000:
        return _dec("%.0f km", m / 1000, lang)
    if m >= 1000:
        return _dec("%.1f km", m / 1000, lang)
    return "%d m" % round(m)


def duration(sec: float, lang: str | None = None) -> str:
    sec = int(round(sec or 0))
    if sec < 60:
        return f"{sec} s"
    m = sec // 60
    if m < 60:
        return f"{m} min"
    return f"{m // 60} h {m % 60:02d} min"


def speed(yards: float, sec: float, lang: str | None = None) -> str:
    if not sec:
        return "–"
    return _dec("%.1f km/h", (yards * 0.9144 / 1000) / (sec / 3600), lang)


def title(act: dict) -> str:
    return act.get("name") or act.get("auto") or "Heatline"


def safe_filename(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", s)[:60] or "route"
