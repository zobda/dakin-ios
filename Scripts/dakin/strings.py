#!/usr/bin/env python3
"""Applies Dakin's text to Session's string catalogues before a build.

The catalogues come from Session's translation pipeline and hold about a
hundred languages, so they are changed at build time rather than in the
repository: merging Session's updates then stays a plain merge.

- Keeps Arabic and English only.
- Replaces the name Session with Dakin, except where it names Session's
  foundation, network or token, which stay as credits.
- Sets Dakin's own wording for a few strings.

Run from the repository root: python3 Scripts/dakin/strings.py
"""

import json
import re
import sys

CATALOGUES = [
    "Session/Meta/Translations/Localizable.xcstrings",
    "Session/Meta/Translations/InfoPlist.xcstrings",
]
LANGUAGES = {"en", "ar"}
NAME = re.compile(r"\bSession\b(?! (?:Technology|Foundation|Network|Token))")

# Dakin's own wording: one light and one dark theme, and the app name.
OVERRIDES = {
    "appearanceThemesClassicLight": {"en": "Light", "ar": "فاتح"},
    "appearanceThemesClassicDark": {"en": "Dark", "ar": "داكن"},
    "CFBundleDisplayName": {"en": "Dakin", "ar": "Dakin"},
    "CFBundleName": {"en": "Dakin", "ar": "Dakin"},
}


def rename(node):
    if isinstance(node, dict):
        return {k: (NAME.sub("Dakin", v) if k == "value" and isinstance(v, str) else rename(v)) for k, v in node.items()}
    if isinstance(node, list):
        return [rename(v) for v in node]
    return node


def apply(path):
    with open(path, encoding="utf-8") as f:
        catalogue = json.load(f)

    for key, entry in catalogue["strings"].items():
        localizations = entry.get("localizations")
        if localizations is None:
            continue
        localizations = {lang: rename(v) for lang, v in localizations.items() if lang in LANGUAGES}
        for lang, text in OVERRIDES.get(key, {}).items():
            localizations[lang] = {"stringUnit": {"state": "translated", "value": text}}
        entry["localizations"] = localizations

    with open(path, "w", encoding="utf-8") as f:
        json.dump(catalogue, f, ensure_ascii=False, indent=2, separators=(",", " : "))
        f.write("\n")

    left = sum(
        1
        for entry in catalogue["strings"].values()
        for lang, v in entry.get("localizations", {}).items()
        if NAME.search(json.dumps(v, ensure_ascii=False))
    )
    print(f"{path}: {len(catalogue['strings'])} strings, {left} still name Session")
    return left


if __name__ == "__main__":
    sys.exit(1 if sum(apply(p) for p in CATALOGUES) else 0)
