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
    "onboardingAccountCreate": {"en": "Create account", "ar": "إنشاء حساب"},
    "onboardingAccountExists": {"en": "I have an account", "ar": "عندي حساب"},
    "onboardingTosPrivacy": {
        "en": "By using this service, you agree to the <b>Terms</b> and <b>Privacy Policy</b>",
        "ar": "باستخدامك للخدمة، توافق على <b>الشروط</b> و<b>سياسة الخصوصية</b>",
    },
    "CFBundleName": {"en": "Dakin", "ar": "Dakin"},
}

# Dakin's own strings, added to Localizable.xcstrings.
ADDED = {
    # Welcome
    "dakinWelcomeTitle": {"en": "Your privacy, in your pocket.", "ar": "خصوصيتك في جيبك."},
    "dakinBubble1": {"en": "Welcome to Dakin", "ar": "أهلًا فيك في Dakin"},
    "dakinBubble2": {"en": "What can I do with it?", "ar": "وش أقدر أسوي فيه؟"},
    "dakinBubble3": {
        "en": "A six-digit number to reach people, and nobody sees your phone number",
        "ar": "رقم من ٦ أرقام تتواصل فيه مع الناس، وجوالك ما يشوفه أحد",
    },
    "dakinBubble4": {
        "en": "And a private email to sign up to stores instead of your own",
        "ar": "وإيميل خاص تسجّل فيه بالمتاجر بدل إيميلك",
    },
    "dakinBubble5": {"en": "And the stores?", "ar": "والمتاجر؟"},
    "dakinBubble6": {
        "en": "Order from them inside Dakin without downloading their apps",
        "ar": "تطلب منها من داخل Dakin بدون ما تحمّل تطبيقاتها",
    },
    "dakinBubble7": {
        "en": "And all your orders and invoices arrive in your My Box",
        "ar": "وطلباتك وفواتيرك كلها توصل صندوقك My Box",
    },
    "dakinGuest": {"en": "Browse as a guest", "ar": "تصفح كزائر"},
    # Phone and code
    "dakinPhoneTitle": {"en": "Your phone number", "ar": "رقم جوالك"},
    "dakinPhoneDescription": {
        "en": "For verification only. It never shows in the app, and nobody you talk to sees it.",
        "ar": "للتوثيق فقط. ما يظهر في التطبيق، ولا يشوفه أي أحد تتواصل معه.",
    },
    "dakinPhoneSend": {"en": "Send the code", "ar": "أرسل الكود"},
    "dakinPhoneInvalid": {"en": "Check the phone number", "ar": "تأكد من رقم الجوال"},
    "dakinCodeTitle": {"en": "Enter the code", "ar": "أدخل الكود"},
    "dakinCodeDescription": {"en": "We sent a 6-digit code to your phone", "ar": "أرسلنا كود من ٦ أرقام لجوالك"},
    "dakinCodeVerify": {"en": "Verify", "ar": "تحقق"},
    "dakinCodeInvalid": {"en": "The code is 6 digits", "ar": "الكود ٦ أرقام"},
    "dakinCodeWrong": {"en": "Wrong code", "ar": "الكود غلط"},
    "dakinCodeExpired": {"en": "This code has expired. Ask for a new one.", "ar": "انتهى الكود. اطلب كود جديد."},
    # Name
    "dakinNameTitle": {"en": "Choose your name", "ar": "اختر اسمك"},
    "dakinNameDescription": {
        "en": "People you talk to see it, and you can change it any time.",
        "ar": "يشوفه اللي تتواصل معهم، وتقدر تغيّره متى ما بغيت.",
    },
    # Plan
    "dakinPlanTitle": {"en": "Choose your plan", "ar": "اختر باقتك"},
    "dakinPlanDescription": {"en": "A number and an email together.", "ar": "رقم وإيميل مع بعض."},
    "dakinPlanRandom": {"en": "Random", "ar": "عشوائي"},
    "dakinPlanRandomDescription": {
        "en": "We give you a number, and you can pick from 5 others. Your email comes automatically, with digits.",
        "ar": "النظام يعطيك رقم، وتقدر تختار من ٥ أرقام ثانية. والإيميل يجيك تلقائي ومعه أرقام.",
    },
    "dakinPlanSpecial": {"en": "Special", "ar": "مميز"},
    "dakinPlanSpecialDescription": {
        "en": "You choose your special number, and your special email without digits.",
        "ar": "تختار رقمك المميز، وتختار إيميلك المميز بدون أرقام.",
    },
    "dakinPrice": {"en": "{amount} SAR", "ar": "{amount} ريال"},
    "dakinPriceLater": {"en": "Price to be set later", "ar": "السعر يتحدد لاحقًا"},
    # Number and email
    "dakinNumberTitle": {"en": "Choose your number", "ar": "اختر رقمك"},
    "dakinNumberRandomDescription": {
        "en": "We picked a number for you, and you can swap it for one of these. These numbers are shown once only.",
        "ar": "اخترنا لك رقم، وتقدر تغيّره بواحد من هذي. الأرقام تطلع لك مرة وحدة فقط.",
    },
    "dakinSpecialNumberTitle": {"en": "Choose your special number", "ar": "اختر رقمك المميز"},
    "dakinSpecialEmailTitle": {"en": "Choose your special email", "ar": "اختر إيميلك المميز"},
    "dakinNumberSpecialPlaceholder": {"en": "Six-digit number", "ar": "رقم من ست خانات"},
    "dakinNumberInvalid": {"en": "Six digits, not starting with 0", "ar": "ست أرقام، وما يبدأ بصفر"},
    "dakinNumberAvailable": {"en": "This number is available", "ar": "الرقم متاح"},
    "dakinNumberTaken": {"en": "This number is taken", "ar": "الرقم محجوز"},
    "dakinEmailPlaceholder": {"en": "name", "ar": "name"},
    "dakinEmailHint": {
        "en": "Write the name in English only; the domain is added for you",
        "ar": "اكتب الاسم بس بالإنقليزي، والدومين ينضاف لحاله",
    },
    "dakinEmailInvalid": {
        "en": "English letters only, 3 to 20, no digits",
        "ar": "حروف إنقليزية بس، من ٣ إلى ٢٠ حرف، بدون أرقام",
    },
    "dakinEmailAvailable": {"en": "This email is available", "ar": "الإيميل متاح"},
    "dakinEmailTaken": {"en": "This email is taken", "ar": "الإيميل محجوز"},
    "dakinEmailYours": {"en": "Your email", "ar": "إيميلك"},
    # Payment
    "dakinPaymentTitle": {"en": "Order summary", "ar": "ملخص الطلب"},
    "dakinPaymentPlan": {"en": "Plan", "ar": "الباقة"},
    "dakinPaymentAmount": {"en": "Amount", "ar": "المبلغ"},
    "dakinPaymentKind": {"en": "Payment", "ar": "الدفع"},
    "dakinPaymentOnce": {"en": "One payment", "ar": "دفعة وحدة"},
    "dakinPaymentSafe": {
        "en": "Payment is secure through the App Store or Google Play",
        "ar": "الدفع آمن عن طريق App Store أو Google Play",
    },
    "dakinPay": {"en": "Pay", "ar": "ادفع"},
    # Sign-in code
    "dakinPinTitle": {"en": "Sign-in code", "ar": "رمز الدخول"},
    "dakinPinDescription": {
        "en": "You use it with your six-digit number when you open Dakin on a new phone.",
        "ar": "تدخل فيه مع رقمك السداسي لما تفتح من جوال جديد.",
    },
    "dakinPinPlaceholder": {"en": "6-digit code", "ar": "رمز من ٦ أرقام"},
    "dakinPinConfirm": {"en": "Confirm the code", "ar": "أكّد الرمز"},
    "dakinPinFaceID": {"en": "Sign in with Face ID", "ar": "الدخول ببصمة الوجه"},
    "dakinPinInvalid": {"en": "The code is 6 digits", "ar": "الرمز ٦ أرقام"},
    "dakinPinMismatch": {"en": "The two codes don't match", "ar": "الرمزين مو نفس بعض"},
    "dakinDoneTitle": {"en": "Your account is ready", "ar": "تم إنشاء حسابك"},
    # I have an account
    "dakinLoginTitle": {"en": "Sign in", "ar": "تسجيل الدخول"},
    "dakinLoginNumber": {"en": "Your six-digit number", "ar": "رقمك السداسي"},
    "dakinLoginForgot": {
        "en": "Forgot the code? We'll send a code to your registered phone",
        "ar": "نسيت الرمز؟ نرسل كود لجوالك المسجّل",
    },
    "dakinLogin": {"en": "Sign in", "ar": "دخول"},
    "dakinLoginWrong": {"en": "The number or the code is wrong", "ar": "الرقم أو الرمز غلط"},
    "dakinLoginLocked": {
        "en": "Too many tries. Wait a while, or use \"Forgot the code?\"",
        "ar": "محاولات كثيرة. انتظر شوي، أو استخدم «نسيت الرمز؟»",
    },
    # Guest
    "dakinGuestBanner": {"en": "You're browsing as a guest.", "ar": "أنت تتصفح كزائر."},
    "dakinGuestRegister": {"en": "Sign up now", "ar": "سجّل الحين"},
    "dakinGuestBody": {
        "en": "Sign up to get your number and email, and to talk to people.",
        "ar": "سجّل عشان يصير لك رقم وإيميل وتتواصل مع الناس.",
    },
    # General
    "dakinErrorLimit": {"en": "Too many tries. Try again later.", "ar": "محاولات كثيرة. حاول بعد شوي."},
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
