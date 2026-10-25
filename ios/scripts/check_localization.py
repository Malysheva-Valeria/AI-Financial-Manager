#!/usr/bin/env python3
"""Localization check for the app and the widget (uk + en).

Fails (exit 1) when:
  * a string used in code (Text("..."), Button("..."), "...".localized, ...) has no key in
    uk or en Localizable.strings;
  * a user-facing assignment (errorMessage = "...") is not localized;
  * uk and en files do not have the same set of keys;
  * a uk value is still English (Latin letters only, same as the key).

Usage:  python3 scripts/check_localization.py
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TARGETS = [
    # (sources, strings folder)
    ("Pet-IOS-Project", "Pet-IOS-Project/Resources"),
    ("FinanceWidget", "FinanceWidget"),
]
# Brand names and units that are the same in both languages.
SAME_IN_BOTH = {"Monobank", "Face ID", "Touch ID", "AI", "OK", "UAH", "Finance Manager"}

KEY = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";', re.M)
AUTO = re.compile(r'\b(?:Text|Button|Label|Toggle|TextField|SecureField|Picker|Section|Link|'
                  r'NavigationLink|ProgressView|LabeledContent|DatePicker)\(\s*"((?:[^"\\]|\\.)*)"')
MODS = re.compile(r'\.(?:navigationTitle|alert|confirmationDialog|accessibilityLabel|'
                  r'accessibilityHint|help)\(\s*"((?:[^"\\]|\\.)*)"')
LOC = re.compile(r'"((?:[^"\\]|\\.)+)"\.localized')
COMP = re.compile(r'\b(?:title|message|subtitle|label|placeholder|explanation|buttonTitle|'
                  r'actionTitle):\s*"((?:[^"\\]|\\.)+)"')
ASSIGN = re.compile(r'(?:errorMessage|createError|saveError|deleteError|syncMessage|reminderError|'
                    r'biometricError|message)\s*=\s*"((?:[^"\\]|\\.)+)"(?!\.localized)')


def load(folder, lang):
    path = os.path.join(ROOT, folder, f"{lang}.lproj", "Localizable.strings")
    return {k.replace('\\"', '"'): v for k, v in KEY.findall(open(path, encoding="utf-8").read())}


def interpolated_key(literal):
    """Text("\\(n) days left") is looked up as "%lld days left" (Int) or "%@" (anything else)."""
    out, i = [], 0
    while i < len(literal):
        if literal.startswith("\\(", i):
            depth, j = 1, i + 2
            while j < len(literal) and depth:
                depth += {"(": 1, ")": -1}.get(literal[j], 0)
                j += 1
            expr = literal[i + 2:j - 1]
            out.append("%lld" if re.fullmatch(r"[\w.]*(daysLeft|count|Count)", expr) else "%@")
            i = j
        else:
            out.append(literal[i])
            i += 1
    return "".join(out)


problems = []
for sources, strings in TARGETS:
    uk, en = load(strings, "uk"), load(strings, "en")
    for k in sorted(set(uk) ^ set(en)):
        problems.append(f"{strings}: key only in {'uk' if k in uk else 'en'}: \"{k}\"")
    for k, v in sorted(uk.items()):
        if v == k and re.search(r"[A-Za-z]", v) and not re.search(r"[А-Яа-яІіЇїЄєҐґ]", v) \
                and v not in SAME_IN_BOTH and re.search(r"[a-z]{3}", v):
            problems.append(f"{strings}: uk value is still English: \"{k}\"")

    for f in glob.glob(os.path.join(ROOT, sources, "**", "*.swift"), recursive=True):
        rel = os.path.relpath(f, ROOT)
        src = re.split(r"#Preview", open(f, encoding="utf-8").read())[0]
        for i, line in enumerate(src.split("\n"), 1):
            if line.strip().startswith("//"):
                continue
            for rx in (AUTO, MODS, LOC, COMP):
                for literal in rx.findall(line):
                    if not re.search(r"[A-Za-z]", literal):
                        continue
                    key = interpolated_key(literal) if "\\(" in literal else literal
                    if not re.search(r"[A-Za-z]", re.sub(r"%(lld|@)", "", key)):
                        continue  # only numbers and placeholders: nothing to translate
                    if "\\(" in literal and rx is not AUTO:
                        continue  # runtime-built strings are not lookup keys
                    missing = [lang for lang, keys in (("uk", uk), ("en", en)) if key not in keys]
                    if missing:
                        problems.append(f"{rel}:{i}: no {'/'.join(missing)} key for \"{key}\"")
            for literal in ASSIGN.findall(line):
                problems.append(f"{rel}:{i}: unlocalized assignment \"{literal}\"")

if problems:
    print(f"Localization problems: {len(problems)}")
    for p in problems:
        print("  " + p)
    sys.exit(1)
print("Localization OK: every key exists in uk and en, nothing left unlocalized.")
