"""Reference decoder for Heatline's foreverline.de export (format 1), see
docs/data-format.md. The Foreverline app/server can port this; the tests
check it against data written by the real addon."""
from __future__ import annotations


def decode_cells(text: str) -> dict[int, int]:
    """"5,1.3,y" -> {5: 1, 6: 3, 40: 1}: gaps between sorted cell indexes in
    base 36, an optional ".count" (base 36, default 1)."""
    cells, idx = {}, 0
    for part in filter(None, (text or "").split(",")):
        gap, _, count = part.partition(".")
        idx += int(gap, 36)
        cells[idx] = int(count, 36) if count else 1
    return cells


def decode_track(text: str) -> list[tuple[float, float]]:
    """"1234,5000,1300,5100" -> [(0.1234, 0.5), (0.13, 0.51)]"""
    nums = [int(n) / 10000 for n in (text or "").split(",") if n]
    return list(zip(nums[0::2], nums[1::2]))


def cell_center(index: int, cols: int, rows: int) -> tuple[float, float]:
    """Middle of a cell as a map position 0..1 (x east, y south)."""
    c, r = index % cols, index // cols
    return (c + 0.5) / cols, (r + 0.5) / rows


def by_id(v) -> dict:
    """Tables keyed by map ID: a Lua reader may turn keys 1..n into a list;
    this gives a dict {int: value} either way."""
    if isinstance(v, list):
        return {i + 1: x for i, x in enumerate(v)}
    return {int(k): x for k, x in (v or {}).items()}
