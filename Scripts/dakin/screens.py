#!/usr/bin/env python3
"""Runs the simulator build and saves screenshots of its first screens.

Used by .github/workflows/screens.yml to check layouts (Arabic and English,
light and dark) without a Mac. The app's debug-only `-DakinAutoPilot`
argument creates an account and opens Settings on its own, so no UI
automation tool is needed.

Usage: python3 screens.py <udid> <bundle id> <app path> <out dir> <language>
"""

import os
import subprocess
import sys
import time

UDID, BUNDLE, APP, OUT, LANG = sys.argv[1:6]
os.makedirs(OUT, exist_ok=True)


def simctl(*args):
    subprocess.run(["xcrun", "simctl", *args], check=False)


def shot(name):
    path = os.path.join(OUT, f"{LANG}-{name}.png")
    simctl("io", UDID, "screenshot", path)
    print("saved", path, flush=True)


def launch(*extra):
    simctl("terminate", UDID, BUNDLE)
    simctl("launch", UDID, BUNDLE, "-AppleLanguages", f"({LANG})", "-AppleLocale", LANG, "-DakinAutoPilot", *extra)


simctl("uninstall", UDID, BUNDLE)
simctl("install", UDID, APP)
simctl("ui", UDID, "appearance", "light")

launch()
for seconds, name in [(4, "01-start"), (8, "02-name"), (20, "03-home"), (20, "04-settings")]:
    time.sleep(seconds)
    shot(f"light-{name}")

simctl("ui", UDID, "appearance", "dark")
launch()
time.sleep(25)
shot("dark-05-settings")

# Settings again with the candidate right-to-left fix switched on
simctl("ui", UDID, "appearance", "light")
launch("-DakinRTLFix")
time.sleep(25)
shot("light-06-settings-rtlfix")
