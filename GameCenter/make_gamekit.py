#!/usr/bin/env python3
"""Turns achievements.json and the pictures into `Achievements.gamekit`, the GameKit configuration of Xcode 26 and newer.

Usage: python3 GameCenter/make_gamekit.py
Xcode can send that file to App Store Connect, and use it to test without App Store Connect. Apple does not document
the format; this follows what Xcode itself writes.
"""
import json
import pathlib
import shutil

HERE = pathlib.Path(__file__).parent
PREFIX = "com.mrfeet.jokeren."
LOCALES = {"nl": "nl-NL", "en": "en-US"}

achievements, texts, images = [], {}, {}
target = HERE / "Achievements.gamekit"
shutil.rmtree(target, ignore_errors=True)
target.mkdir()
for item in json.loads((HERE / "achievements.json").read_text()):
    full = PREFIX + item["id"]
    achievements.append({
        "activityProperties": {}, "archived": False, "points": item["points"], "referenceName": item["en"]["title"],
        "repeatable": False, "showBeforeEarned": True, "vendorIdentifier": full,
    })
    texts[full] = []
    for language, locale in LOCALES.items():
        text, local = item[language], f"{full}-{locale}"
        texts[full].append({"localID": local, "locale": locale, "name": text["title"],
                            "beforeEarnedDescription": text["before"], "afterEarnedDescription": text["after"]})
        # A picture belongs to a language; Xcode keeps them in a folder per language.
        url = f"{locale}/AchievementImage-{local}.jpeg"
        (target / locale).mkdir(exist_ok=True)
        shutil.copy(HERE / "images" / f"{item['id']}.jpg", target / url)
        images[local] = [{"localID": local, "url": url}]
(target / "gameCenterResources.json").write_text(json.dumps({
    "meta": {"version": "2024-11-15"},
    "resources": {"achievementImages": images, "achievementLocalizations": texts, "achievements": achievements},
}, indent=2, ensure_ascii=False, sort_keys=True) + "\n")
