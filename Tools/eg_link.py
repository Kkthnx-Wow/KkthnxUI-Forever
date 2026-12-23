"""Reads Efficient Games' EG Link output for quest-pins.py and service-pins.py.

The data covers WoW Forever and is licensed under CC BY 4.0:
https://github.com/JIVESCORP/eg-link-output-wowf

Both scripts take a folder with these files of it, from data/wowf/<build>/:
    npcs.<build>.json, trainers.<build>.json    npcs.json and trainers.json of every
                                                build, renamed to its build number
    creatures.<build>.json                      creature_details.enUS.json of a few
                                                late builds
    quests.enUS.json, quest_scan.json,
    quest_prerequisites.json                    of the newest build
"""

import glob
import json
import math
import os
import re
from collections import Counter

CONTINENTS = {947, 1414, 1415}
SIDES = {"Alliance": "A", "Horde": "H"}


class Data:
    def __init__(self, folder):
        self.folder = folder
        self._creatures = None

    def load(self, name):
        with open(os.path.join(self.folder, name), encoding="utf-8") as handle:
            return json.load(handle)

    def builds(self, name):
        """A dataset of every build, oldest first, so what a newer one says wins."""
        files = glob.glob(os.path.join(glob.escape(self.folder), name + ".*.json"))
        numbers = sorted(int(re.search(r"\.(\d+)\.json$", path)[1]) for path in files)
        if not numbers:
            raise SystemExit(f"no {name}.<build>.json in {self.folder}")
        for number in numbers:
            yield self.load(f"{name}.{number}.json")

    @property
    def build(self):
        """The client build of the quest data. It goes into a Lua comment, so only a
        plain version number will do."""
        build = self.load("quests.enUS.json")["meta"]["clientBuild"]
        if not re.fullmatch(r"[0-9]+(\.[0-9]+)*", str(build)):
            raise SystemExit(f"bad build {build!r}")
        return build

    @property
    def creatures(self):
        """NPC ID to its English name and title."""
        if self._creatures is None:
            self._creatures = {}
            for data in self.builds("creatures"):
                for number, record in data["creatures"].items():
                    self._creatures[int(number)] = (record["name"], record.get("title") or "")
        return self._creatures

    def name(self, number, seen):
        """An NPC's English name. Players' files hold it in their own language."""
        return self.creatures.get(number, (seen,))[0]


def english(name):
    return all(ord(letter) < 0x250 or letter in "’‘–" for letter in name)


def one_line(text):
    """Text for one line of a Lua string. Stops at a line break, another control
    character or the end of a long string, which could become code."""
    if "]]" in text or not text.isprintable():
        raise SystemExit(f"bad text {text!r}")
    return text


def zone_spots(record):
    """The positions on a zone's map, as numbers and nothing else."""
    spots = [{"uiMap": int(p["uiMap"]), "mapX": float(p["mapX"]), "mapY": float(p["mapY"])} for p in record["positions"] if p.get("uiMap")]
    return [p for p in spots if p["uiMap"] not in CONTINENTS]


def middle(positions):
    """The seen position closest to all others, on the map most of them are on."""
    home = Counter(p["uiMap"] for p in positions).most_common(1)[0][0]
    spots = [(p["mapX"], p["mapY"]) for p in positions if p["uiMap"] == home]
    x, y = min(spots, key=lambda a: sum(math.dist(a, b) for b in spots))
    return home, x, y
