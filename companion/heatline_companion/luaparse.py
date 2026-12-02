"""Reads WoW SavedVariables files: `Name = <value>` assignments where the
values are Lua tables, strings, numbers, booleans and nil, as the game
writes them (with `-- [1]` comments). Only that subset of Lua, nothing runs.

    parse_saved_variables(text) -> {"HeatlineCharDB": {...}, ...}

Tables become dicts; a table whose keys are exactly 1..n becomes a list.
"""
from __future__ import annotations

import re

__all__ = ["parse_saved_variables", "LuaParseError"]


class LuaParseError(ValueError):
    pass


_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "\n": "\n",
            "a": "\a", "b": "\b", "f": "\f", "v": "\v"}
_NUMBER = re.compile(r"-?(?:0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)")
_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


class _Parser:
    def __init__(self, text: str):
        self.s = text
        self.i = 0
        self.n = len(text)

    # -- low level -------------------------------------------------------
    def error(self, msg: str):
        line = self.s.count("\n", 0, self.i) + 1
        raise LuaParseError(f"line {line}: {msg}")

    def skip(self):
        s, n = self.s, self.n
        while self.i < n:
            c = s[self.i]
            if c in " \t\r\n,;":
                self.i += 1
            elif s.startswith("--", self.i):
                if s.startswith("--[[", self.i):
                    end = s.find("]]", self.i + 4)
                    self.i = n if end < 0 else end + 2
                else:
                    end = s.find("\n", self.i)
                    self.i = n if end < 0 else end + 1
            else:
                break

    def peek(self) -> str:
        return self.s[self.i] if self.i < self.n else ""

    def expect(self, ch: str):
        self.skip()
        if self.peek() != ch:
            self.error(f"expected {ch!r}, got {self.peek()!r}")
        self.i += 1

    # -- values ----------------------------------------------------------
    def value(self):
        self.skip()
        c = self.peek()
        if c == "{":
            return self.table()
        if c in "\"'":
            return self.string()
        if c == "[" and self.s.startswith("[[", self.i):
            end = self.s.find("]]", self.i + 2)
            if end < 0:
                self.error("unfinished long string")
            v = self.s[self.i + 2:end]
            self.i = end + 2
            return v
        m = _NUMBER.match(self.s, self.i)
        if m and (c.isdigit() or c in "-."):
            self.i = m.end()
            txt = m.group(0)
            if txt.lower().startswith(("0x", "-0x")):
                return int(txt, 16)
            if re.fullmatch(r"-?\d+", txt):
                return int(txt)
            return float(txt)
        m = _NAME.match(self.s, self.i)
        if m:
            word = m.group(0)
            self.i = m.end()
            if word == "true":
                return True
            if word == "false":
                return False
            if word == "nil":
                return None
            self.error(f"unexpected name {word!r}")
        self.error(f"unexpected {c!r}")

    def string(self) -> str:
        q = self.s[self.i]
        self.i += 1
        out = []
        s, n = self.s, self.n
        while self.i < n:
            c = s[self.i]
            if c == q:
                self.i += 1
                return "".join(out)
            if c == "\\":
                self.i += 1
                e = s[self.i] if self.i < n else ""
                if e.isdigit():
                    m = re.match(r"\d{1,3}", s[self.i:])
                    out.append(chr(int(m.group(0))))
                    self.i += len(m.group(0))
                    continue
                out.append(_ESCAPES.get(e, e))
                self.i += 1
                continue
            out.append(c)
            self.i += 1
        self.error("unfinished string")

    def table(self):
        self.expect("{")
        items: dict = {}
        next_index = 1
        while True:
            self.skip()
            c = self.peek()
            if c == "}":
                self.i += 1
                break
            if c == "":
                self.error("unfinished table")
            if c == "[" and not self.s.startswith("[[", self.i):
                self.i += 1
                key = self.value()
                self.expect("]")
                self.expect("=")
                items[key] = self.value()
            else:
                m = _NAME.match(self.s, self.i)
                after = m and self.s[m.end():m.end() + 40].lstrip()
                if m and after.startswith("=") and not after.startswith("=="):
                    self.i = m.end()
                    self.expect("=")
                    items[m.group(0)] = self.value()
                else:
                    items[next_index] = self.value()
                    next_index += 1
        # drop nil entries, turn 1..n tables into lists
        items = {k: v for k, v in items.items() if v is not None}
        if items and all(isinstance(k, int) for k in items) and set(items) == set(range(1, len(items) + 1)):
            return [items[k] for k in range(1, len(items) + 1)]
        return items

    # -- the file --------------------------------------------------------
    def assignments(self) -> dict:
        out = {}
        while True:
            self.skip()
            if self.i >= self.n:
                return out
            m = _NAME.match(self.s, self.i)
            if not m:
                self.error("expected a name")
            self.i = m.end()
            self.expect("=")
            out[m.group(0)] = self.value()


def parse_saved_variables(text: str) -> dict:
    if text.startswith("﻿"):
        text = text[1:]
    return _Parser(text).assignments()
