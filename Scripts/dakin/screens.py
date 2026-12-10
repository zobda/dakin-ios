#!/usr/bin/env python3
"""Drives the simulator build through its first screens and saves screenshots.

Used by .github/workflows/screens.yml to check layouts (light, dark, Arabic,
English) without a Mac. Needs idb (fb-idb and idb-companion) and a booted
simulator with the app installed.

Usage: python3 screens.py <udid> <bundle id> <out dir> <language>
"""

import json
import os
import subprocess
import sys
import time

UDID, BUNDLE, OUT, LANG = sys.argv[1:5]
os.makedirs(OUT, exist_ok=True)


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True).stdout


def shot(name):
    path = os.path.join(OUT, f"{LANG}-{name}.png")
    run("xcrun", "simctl", "io", UDID, "screenshot", path)
    print("saved", path, flush=True)


def elements():
    try:
        return json.loads(run("idb", "ui", "describe-all", "--udid", UDID, "--json"))
    except Exception as error:  # the tree can be briefly unavailable during transitions
        print("describe-all failed:", error, flush=True)
        return []


def tap(identifier, timeout=30):
    """Taps the first element whose identifier or label matches, waiting for it to appear."""
    end = time.time() + timeout
    while time.time() < end:
        for e in elements():
            if identifier in (e.get("AXUniqueId"), e.get("AXLabel")):
                f = e["frame"]
                run("idb", "ui", "tap", "--udid", UDID, str(f["x"] + f["width"] / 2), str(f["y"] + f["height"] / 2))
                print("tapped", identifier, flush=True)
                return True
        time.sleep(1)
    print("not found:", identifier, flush=True)
    return False


def step(name, identifier, wait=3):
    ok = tap(identifier)
    time.sleep(wait)
    shot(name)
    return ok


run("xcrun", "simctl", "launch", UDID, BUNDLE, "-AppleLanguages", f"({LANG})", "-AppleLocale", LANG)
time.sleep(12)
shot("01-landing")

if step("02-name", "Create account button"):
    tap("Enter display name")
    run("idb", "ui", "text", "--udid", UDID, "Ahmed")
    time.sleep(1)
    step("03-after-continue", "Continue", wait=25)
    step("04-settings", "User settings", wait=4)
    run("idb", "ui", "swipe", "--udid", UDID, "200", "700", "200", "250")
    time.sleep(2)
    shot("05-settings-bottom")
