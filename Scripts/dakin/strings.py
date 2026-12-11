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

# Dakin's own strings, added to Localizable.xcstrings.
ADDED = {
    "dakinNumberTitle": {"en": "Choose your number", "ar": "اختر رقمك"},
    "dakinNumberDescription": {
        "en": "Your six-digit number is how people find you on Dakin. You share it instead of the long Account ID.",
        "ar": "رقمك من ست خانات هو اللي يوصلك فيه الناس على Dakin، وتشاركه بدل المعرّف الطويل.",
    },
    "dakinNumberRandom": {"en": "Random", "ar": "عشوائي"},
    "dakinNumberSpecial": {"en": "Special", "ar": "مميز"},
    "dakinNumberRandomDescription": {
        "en": "Pick one of these six. They are offered once.",
        "ar": "اختر واحد من هذي الستة. تنعرض مرة وحدة.",
    },
    "dakinNumberSpecialPlaceholder": {"en": "Type a six-digit number", "ar": "اكتب رقم من ست خانات"},
    "dakinNumberAvailable": {"en": "This number is available", "ar": "الرقم متاح"},
    "dakinNumberTaken": {"en": "This number is taken", "ar": "الرقم محجوز"},
    "dakinNumberError": {"en": "Something went wrong. Try again.", "ar": "صار خطأ. حاول مرة ثانية."},
    "dakinNumberNotFound": {"en": "No account has this number", "ar": "ما فيه حساب بهذا الرقم"},
    "dakinNumberYours": {"en": "Your number", "ar": "رقمك"},
    "dakinInvite": {
        "en": "Message me on Dakin. My number is:",
        "ar": "راسلني على Dakin. رقمي:",
    },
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

    if path.endswith("Localizable.xcstrings"):
        for key, texts in ADDED.items():
            catalogue["strings"][key] = {
                "extractionState": "manual",
                "localizations": {
                    lang: {"stringUnit": {"state": "translated", "value": text}} for lang, text in texts.items()
                },
            }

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
