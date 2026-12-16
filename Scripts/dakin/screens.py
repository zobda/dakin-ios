#!/usr/bin/env python3
"""Runs the simulator build and saves screenshots of its first screens.

Used by .github/workflows/screens.yml to check layouts (Arabic and English,
light and dark) without a Mac. The app's debug-only `-DakinAutoPilot`
argument walks sign-up and opens Settings on its own, so no UI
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


def fresh(appearance):
    simctl("uninstall", UDID, BUNDLE)
    simctl("install", UDID, APP)
    simctl("ui", UDID, "appearance", appearance)


def shots(prefix, seconds, step):
    """Shoots on the clock: a screenshot itself takes a few seconds, so sleeping a fixed step drifts."""
    start = time.time()
    for index in range(seconds // step):
        time.sleep(max(0, start + (index + 1) * step - time.time()))
        shot(f"{prefix}-{index + 1:02d}")


def saved_number():
    """The auto-pilot writes the number it bought into the app's Documents folder."""
    result = subprocess.run(
        ["xcrun", "simctl", "get_app_container", UDID, BUNDLE, "data"], capture_output=True, text=True, check=False
    )
    try:
        with open(os.path.join(result.stdout.strip(), "Documents", "dakin-autopilot-number.txt")) as file:
            return file.read().strip()
    except OSError:
        return None


# 1. A new account on the random plan: each step waits about 6 seconds, a shot every 3 catches each one
fresh("light")
launch()
shots("light", 120, 3 if LANG == "ar" else 6)

if LANG == "ar":
    # 2. Signing in with that number on a fresh install, in dark mode
    number = saved_number()
    print("number", number, flush=True)
    if number:
        fresh("dark")
        launch("-DakinAutoLogin", number)
        shots("login", 70, 4)

    # 3. A new account on the special plan
    fresh("light")
    launch("-DakinAutoPlan", "special")
    shots("special", 120, 4)
else:
    simctl("ui", UDID, "appearance", "dark")
    launch()
    time.sleep(90)
    shot("dark-settings")
