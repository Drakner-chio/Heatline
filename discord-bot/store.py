"""What the bot keeps in /data: the channel to post in, and which activities
of which character it has already seen (so nothing is posted twice)."""
from __future__ import annotations

import json
import os
from pathlib import Path

KEEP_PER_CHAR = 3000


def activity_key(a: dict) -> str:
    """id plus start time: ids start again at 1 after "Clear everything"."""
    return f"{a.get('id')}|{int(a.get('start') or 0)}"


class Store:
    def __init__(self, folder):
        self.path = Path(folder) / "heatline-discord.json"
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.data = {"channel": None, "seen": {}, "posted": 0}
        if self.path.exists():
            try:
                self.data.update(json.loads(self.path.read_text("utf-8")))
            except (OSError, ValueError):
                pass

    def save(self):
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.data, indent=1, ensure_ascii=False), "utf-8")
        os.replace(tmp, self.path)

    def get(self, key, default=None):
        return self.data.get(key, default)

    def set(self, key, value):
        self.data[key] = value
        self.save()

    # -- activities --------------------------------------------------------
    def new_activities(self, char_key: str, activities: list[dict], backfill: int = 0) -> list[dict]:
        """The activities not seen yet, oldest first. The first upload of a
        character only takes stock (all but the newest `backfill`)."""
        seen = self.data.setdefault("seen", {})
        if char_key not in seen:
            old = activities[:-backfill] if backfill > 0 else activities
            seen[char_key] = [activity_key(a) for a in old]
            self.save()
        done = set(seen[char_key])
        return [a for a in activities if activity_key(a) not in done]

    def mark_posted(self, char_key: str, a: dict):
        lst = self.data.setdefault("seen", {}).setdefault(char_key, [])
        lst.append(activity_key(a))
        del lst[:-KEEP_PER_CHAR]
        self.data["posted"] = self.data.get("posted", 0) + 1
        self.save()

    def characters(self) -> list[str]:
        return sorted(self.data.get("seen", {}))
