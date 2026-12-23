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


def zone_spots(record):
    return [p for p in record["positions"] if p.get("uiMap") and p["uiMap"] not in CONTINENTS]


def middle(positions):
    """The seen position closest to all others, on the map most of them are on."""
    home = Counter(p["uiMap"] for p in positions).most_common(1)[0][0]
    spots = [(p["mapX"], p["mapY"]) for p in positions if p["uiMap"] == home]
    x, y = min(spots, key=lambda a: sum(math.dist(a, b) for b in spots))
    return home, x, y
