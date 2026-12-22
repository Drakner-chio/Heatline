"""Builds Explore_Data.lua: for every exploration challenge of WoW: Forever,
the zone map and, per area to discover, the map piece the game uncovers and
a point inside the area to send you to.

    python3 tools/gen_explore.py            # cached tables/tiles where there
    python3 tools/gen_explore.py --refresh  # download everything again

Sources: the client's own tables and map tiles of the Forever build, as
wago.tools serves them (https://wago.tools/db2/<Table>/csv?build=...,
https://wago.tools/api/casc/<FileDataID>?version=...). Our own code, MIT.

How it joins (the same chain the game uses):
  Achievement "Explore <Zone>" -> CriteriaTree -> Criteria (type 43, explore
  area) -> Asset = WorldMapOverlay. Many criteria still name an overlay of
  an older map art; the overlay on the zone's current art with the same
  area IDs takes its place. The overlay's offset/size is what
  C_MapExplorationInfo.GetExploredMapTextures reports once you've been there
  ("offsetX:offsetY:width:height" is the key). The point to go to is the
  spot of the overlay's own (alpha) texture farthest from its edge, i.e.
  well inside the area as the map draws it.
"""
from __future__ import annotations

import argparse
import collections
import csv
import io
import sys
import time
import urllib.request
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

BUILD = "1.60.1.71346"
ROOT = Path(__file__).resolve().parent.parent
CACHE = Path(__file__).resolve().parent / ".cache"
OUT = ROOT / "Explore_Data.lua"
UA = {"User-Agent": "Mozilla/5.0 (Heatline data generator)"}
TABLES = ["Achievement", "Criteria", "CriteriaTree", "WorldMapOverlay", "WorldMapOverlayTile",
          "UiMapXMapArt", "UiMapArt", "UiMapArtStyleLayer", "UiMap", "AreaTable"]
CONTINENT_ACH = {"Kalimdor": 62355, "Eastern Kingdoms": 62353}
CONTINENT_MAP = {62355: 1414, 62353: 1415}


def fetch(url: str, path: Path, refresh: bool) -> bytes:
    if path.exists() and not refresh:
        return path.read_bytes()
    for attempt in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                data = r.read()
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
            return data
        except Exception as e:  # network hiccup: retry
            if attempt == 3:
                raise RuntimeError(f"{url}: {e}") from e
            time.sleep(2 * (attempt + 1))
    raise AssertionError


def table(name: str, refresh: bool) -> list[dict]:
    data = fetch(f"https://wago.tools/db2/{name}/csv?build={BUILD}", CACHE / f"{name}.csv", refresh)
    return list(csv.DictReader(io.StringIO(data.decode("utf-8"))))


def area_set(o: dict) -> frozenset:
    return frozenset(int(o[f"AreaID_{i}"]) for i in range(4) if int(o[f"AreaID_{i}"]) != 0)


def inside_point(o: dict, tiles: list[dict], tile_size: int, refresh: bool):
    """The point of the overlay texture farthest from its edge, in pixels of
    the texture (None when no tile could be read)."""
    w, h = int(o["TextureWidth"]), int(o["TextureHeight"])
    rows = max(int(t["RowIndex"]) for t in tiles) + 1
    cols = max(int(t["ColIndex"]) for t in tiles) + 1
    alpha = np.zeros((rows * tile_size, cols * tile_size), np.uint8)
    for t in tiles:
        if int(t["LayerIndex"]) != 0:
            continue
        fdid = t["FileDataID"]
        data = fetch(f"https://wago.tools/api/casc/{fdid}?version={BUILD}", CACHE / "tiles" / f"{fdid}.blp", refresh)
        try:
            img = Image.open(io.BytesIO(data)).convert("RGBA")
        except Exception:
            return None
        a = np.asarray(img)[:, :, 3]
        r, c = int(t["RowIndex"]) * tile_size, int(t["ColIndex"]) * tile_size
        alpha[r:r + a.shape[0], c:c + a.shape[1]] = a[:tile_size, :tile_size]
    alpha = alpha[:h, :w]
    mask = (alpha > 128).astype(np.uint8)
    if mask.sum() == 0:
        mask = (alpha > 16).astype(np.uint8)
    if mask.sum() == 0:
        return None
    dist = cv2.distanceTransform(np.pad(mask, 1), cv2.DIST_L2, 5)[1:-1, 1:-1]
    y, x = np.unravel_index(int(np.argmax(dist)), dist.shape)
    return x + 0.5, y + 0.5


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--refresh", action="store_true")
    args = ap.parse_args(argv)
    T = {n: table(n, args.refresh) for n in TABLES}

    ach = {r["ID"]: r for r in T["Achievement"]}
    crit = {r["ID"]: r for r in T["Criteria"]}
    kids = collections.defaultdict(list)
    for r in T["CriteriaTree"]:
        kids[r["Parent"]].append(r)
    overlays = {r["ID"]: r for r in T["WorldMapOverlay"]}
    tiles = collections.defaultdict(list)
    for r in T["WorldMapOverlayTile"]:
        tiles[r["WorldMapOverlayID"]].append(r)
    art_maps = collections.defaultdict(set)
    for r in T["UiMapXMapArt"]:
        if r["PhaseID"] == "0":
            art_maps[int(r["UiMapArtID"])].add(int(r["UiMapID"]))
    style_of = {int(r["ID"]): int(r["UiMapArtStyleID"]) for r in T["UiMapArt"]}
    layer = {int(r["UiMapArtStyleID"]): r for r in T["UiMapArtStyleLayer"] if r["LayerIndex"] == "0"}
    uimap = {int(r["ID"]): r for r in T["UiMap"]}
    zone_by_name = {r["Name_lang"]: int(r["ID"]) for r in T["UiMap"] if r["Type"] == "3"}
    area_name = {int(r["ID"]): r["AreaName_lang"] for r in T["AreaTable"]}

    # overlays on each zone's current art
    current = collections.defaultdict(list)    # uiMapID -> overlays
    for o in overlays.values():
        for m in art_maps.get(int(o["UiMapArtID"]), ()):
            current[m].append(o)

    def leaves(tid, out):
        for r in sorted(kids[tid], key=lambda r: int(r["OrderIndex"])):
            if r["CriteriaID"] != "0":
                out.append(r)
            leaves(r["ID"], out)
        return out

    zones, problems = {}, []
    zone_achs = [a for a in ach.values()
                 if a["Title_lang"].startswith("Explore ") and a["Category"] in ("14777", "14778")]
    for a in sorted(zone_achs, key=lambda a: int(a["ID"])):
        zname = a["Title_lang"][len("Explore "):]
        mapID = zone_by_name.get(zname)
        if not mapID:
            problems.append(f"no zone map for {a['Title_lang']}")
            continue
        art_w = art_h = None
        areas = []
        for leaf in leaves(a["Criteria_tree"], []):
            c = crit.get(leaf["CriteriaID"])
            if not c or c["Type"] != "43":
                continue
            o = overlays.get(c["Asset"])
            if not o:
                problems.append(f"{zname}: criteria {c['ID']} overlay {c['Asset']} missing")
                continue
            if mapID not in art_maps.get(int(o["UiMapArtID"]), ()):   # old art: find its successor
                want = area_set(o)
                same = [x for x in current[mapID] if area_set(x) == want]
                if len(same) != 1:
                    same = [x for x in current[mapID] if area_set(x) & want]
                if len(same) != 1:
                    # no map piece on today's maps: counted by the challenge alone, no point to go to
                    ids = sorted(want)
                    problems.append(f"{zname}: criteria {c['ID']} ({area_name.get(ids[0], '?') if ids else '?'}) "
                                    f"has {len(same)} current overlays - listed without a waypoint")
                    areas.append({"key": None, "areas": ids, "crit": int(c["ID"]), "overlay": int(o["ID"]),
                                  "name": leaf["Description_lang"] or (area_name.get(ids[0], "") if ids else "")})
                    continue
                o = same[0]
            st = layer[style_of[int(o["UiMapArtID"])]]
            art_w, art_h = int(st["LayerWidth"]), int(st["LayerHeight"])
            pt = inside_point(o, tiles[o["ID"]], int(st["TileWidth"]), args.refresh) if tiles[o["ID"]] else None
            ox, oy = int(o["OffsetX"]), int(o["OffsetY"])
            tw, th = int(o["TextureWidth"]), int(o["TextureHeight"])
            if pt is None:   # no texture: the middle of the hit rectangle
                pt = ((int(o["HitRectLeft"]) + int(o["HitRectRight"])) / 2 - ox,
                      (int(o["HitRectTop"]) + int(o["HitRectBottom"])) / 2 - oy)
                problems.append(f"{zname}: overlay {o['ID']} without texture, hit rectangle used")
            ids = sorted(area_set(o))
            areas.append({
                "key": f"{ox}:{oy}:{tw}:{th}", "x": (ox + pt[0]) / art_w, "y": (oy + pt[1]) / art_h,
                "areas": ids, "crit": int(c["ID"]), "overlay": int(o["ID"]),
                "name": leaf["Description_lang"] or (area_name.get(ids[0], "") if ids else ""),
            })
        zones[mapID] = {"ach": int(a["ID"]), "name": zname, "areas": areas,
                        "continent": int(uimap[mapID]["ParentUiMapID"])}

    cont = {}
    for cname, cid in CONTINENT_ACH.items():
        members = []
        for leaf in leaves(ach[str(cid)]["Criteria_tree"], []):
            c = crit[leaf["CriteriaID"]]
            if c["Type"] == "8":
                members.append(int(c["Asset"]))
        cont[cid] = {"name": cname, "map": CONTINENT_MAP[cid], "zones": members}

    write(zones, cont)
    n = sum(len(z["areas"]) for z in zones.values())
    print(f"{len(zones)} zones, {n} areas", file=sys.stderr)
    for p in problems:
        print("  " + p, file=sys.stderr)
    return 0


def q(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write(zones: dict, cont: dict):
    out = [
        f"-- Generated by tools/gen_explore.py from WoW: Forever build {BUILD}. Do not edit by hand.",
        "-- Per zone uiMapID: its exploration challenge and, per area to discover, the map piece the",
        "-- game uncovers (key = offsetX:offsetY:width:height as C_MapExplorationInfo reports it) and a",
        "-- point inside the area (map position 0-1). Names are English, for the tests and as a fallback.",
        "local _, ns = ...",
        "",
        "ns.EXPLORE = {",
        f'    build = "{BUILD}",',
        "    continents = {",
    ]
    for cid, c in sorted(cont.items()):
        out.append(f"        [{cid}] = {{ name = {q(c['name'])}, map = {c['map']}, achs = {{ "
                   + ", ".join(str(a) for a in c["zones"]) + " } },")
    out += ["    },", "    zones = {"]
    for mapID, z in sorted(zones.items()):
        out.append(f"        [{mapID}] = {{ ach = {z['ach']}, continent = {z['continent']}, name = {q(z['name'])}, areas = {{")
        for a in z["areas"]:
            where = (f"key = \"{a['key']}\", x = {a['x']:.4f}, y = {a['y']:.4f}, " if a["key"] else "")
            out.append(f"            {{ {where}crit = {a['crit']}, overlay = {a['overlay']}, "
                       f"area = {a['areas'][0] if a['areas'] else 0}, name = {q(a['name'])} }},")
        out.append("        } },")
    out += ["    },", "}", ""]
    OUT.write_text("\n".join(out), "utf-8")


if __name__ == "__main__":
    sys.exit(main())
