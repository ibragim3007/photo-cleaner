#!/usr/bin/env python3
"""Imports the iOS String Catalog into Android resources.

    python3 android/tools/import_strings.py

Only strings the Kotlin code uses are written. To use a new one: add it to the catalog (or to
"extra"), run this once with --all to learn its name, write `R.string.that_name`, run it again.

`Shared/Localizable.xcstrings` stays the source of truth for wording shared by both apps. Words that
only make sense on an iPhone are reworded by `strings_overrides.json`; copy that exists only on
Android lives there too, under "extra". Resource names come from the English text and are remembered
in `strings_names.json`, so a reworded string keeps its name and the Kotlin code keeps compiling.
"""
import json
import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape

HERE = Path(__file__).resolve().parent
CATALOG = HERE.parent.parent / "Shared" / "Localizable.xcstrings"
RES = HERE.parent / "core" / "resources" / "src" / "main" / "res"
NAMES = HERE / "strings_names.json"
OVERRIDES = HERE / "strings_overrides.json"
LANGUAGES = {"en": "values", "ru": "values-ru"}
#: Every form a language's plurals need; the ones the catalog leaves out repeat "other".
FORMS = {"en": ("one", "other"), "ru": ("one", "few", "many", "other")}
SPEC = re.compile(r"%(?:(\d+)\$)?(lld|@|%)")
KEYWORDS = set("""abstract assert boolean break byte case catch char class const continue default do double else enum
extends false final finally float for goto if implements import in instanceof int interface is long native new null
package private protected public return short static strictfp super switch synchronized this throw throws transient
true try void volatile while""".split())


def slug(key: str) -> list[str]:
    text = SPEC.sub(" ", key).replace("’", "").replace("'", "").lower()
    for word, ours in (("recently deleted", "trash"), ("iphone", "phone"), ("app store", "store"), ("live photo", "motion photo")):
        text = text.replace(word, ours)
    return re.findall(r"[a-z0-9]+", text)


def make_name(key: str, taken: set[str]) -> str:
    words = slug(key) or ["format"]
    if words[0][0].isdigit() or words[0] in KEYWORDS and len(words) == 1:
        words = ["text", *words]
    for count in range(min(6, len(words)), len(words) + 1):
        name = "_".join(words[:count])
        if name not in taken:
            return name
    base, n = "_".join(words[:8]), 2
    while f"{base}_{n}" in taken:
        n += 1
    return f"{base}_{n}"


def to_android(text: str) -> str:
    """printf specs of the catalog → positional Android ones, escaped for XML resources."""
    position = 0
    has_args = any(m.group(2) != "%" for m in SPEC.finditer(text))

    def spec(match: re.Match) -> str:
        nonlocal position
        if match.group(2) == "%":
            return "%%" if has_args else "%"
        position += 1
        index = match.group(1) or position
        return f"%{index}${'d' if match.group(2) == 'lld' else 's'}"

    text = SPEC.sub(spec, text)
    text = escape(text).replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"').replace("\n", "\\n")
    if text[:1] in "@?":
        text = "\\" + text
    # Leading, trailing and doubled spaces only survive inside quotes.
    return f'"{text}"' if text != text.strip() or "  " in text else text


def reword(text: str, rules: list) -> str:
    for pattern, replacement in rules:
        text = re.sub(pattern, replacement, text)
    return text


def values(entry: dict, language: str):
    localization = entry.get("localizations", {}).get(language, {})
    if "stringUnit" in localization:
        return localization["stringUnit"]["value"]
    if "variations" in localization:
        plural = localization["variations"]["plural"]
        # A form may keep its number in a named substitution («%#@swipes@»): spell it out.
        result = {}
        for form, unit in plural.items():
            result[form] = unit["stringUnit"]["value"]
        return result
    if "substitutions" in localization:
        return None
    return None


def used_names() -> set[str]:
    """Names the code mentions: `R.string.x`, `R.plurals.x`, `@string/x`."""
    root = HERE.parent
    pattern = re.compile(r"\b(?:string|plurals)[./](\w+)")
    found = set()
    for module in ("app", "core", "feature"):
        for path in (root / module).rglob("*"):
            if path.suffix in (".kt", ".xml") and "build" not in path.parts and path.parent.name not in LANGUAGES.values():
                found.update(pattern.findall(path.read_text()))
    return found


def main() -> int:
    writes_all = "--all" in sys.argv
    strings = json.loads(CATALOG.read_text())["strings"]
    overrides = json.loads(OVERRIDES.read_text())
    names: dict[str, str] = json.loads(NAMES.read_text()) if NAMES.exists() else {}
    table: dict[str, dict] = {}
    problems = []
    for key, entry in strings.items():
        if not re.search(r"[A-Za-z]", SPEC.sub("", key)):
            continue
        table[key] = {}
        for language in LANGUAGES:
            value = values(entry, language)
            if value is None and language == "en":
                value = key
            if value is None:
                problems.append(f"no {language}: {key}")
                continue
            rules = overrides["replace"].get(language, [])
            fixed = overrides["strings"].get(key, {}).get(language)
            if fixed is not None:
                value = fixed
            elif isinstance(value, dict):
                value = {form: reword(text, rules) for form, text in value.items()}
            else:
                value = reword(value, rules)
            table[key][language] = value
    for key, value in overrides["extra"].items():
        table[key] = {"en": value.get("en", key), "ru": value["ru"]}

    taken = set(names.values())
    for key in table:
        if key not in names:
            names[key] = make_name(key, taken)
            taken.add(names[key])
    names = {key: names[key] for key in sorted(table)}
    NAMES.write_text(json.dumps(names, ensure_ascii=False, indent=1) + "\n")

    if not writes_all:
        used = used_names()
        table = {key: value for key, value in table.items() if names[key] in used}
        problems = [f"no {language}: {key}" for key, value in table.items() for language in LANGUAGES if language not in value]

    leftovers = re.compile(r"iPhone|iOS|App Store|Apple|iCloud|Face ID|Live Photo|Live-фото|Recently Deleted|Недавно удал")
    for language, folder in LANGUAGES.items():
        lines = ['<?xml version="1.0" encoding="utf-8"?>',
                 "<!-- Generated by tools/import_strings.py. Don't edit by hand. -->", "<resources>"]
        for key in sorted(table, key=lambda k: names[k]):
            value = table[key].get(language)
            if value is None:
                continue
            if leftovers.search(str(value)):
                problems.append(f"iOS wording ({language}): {value}")
            is_plural = any(isinstance(v, dict) for v in table[key].values())
            if is_plural:
                forms = value if isinstance(value, dict) else {"other": value}
                lines.append(f'    <plurals name="{names[key]}">')
                for form in FORMS[language]:
                    lines.append(f'        <item quantity="{form}">{to_android(forms.get(form, forms["other"]))}</item>')
                lines.append("    </plurals>")
            else:
                lines.append(f'    <string name="{names[key]}">{to_android(value)}</string>')
        lines.append("</resources>")
        path = RES / folder / "strings.xml"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(lines) + "\n")
    print(f"{len(table)} strings, {len(problems)} notes")
    for problem in problems:
        print(" -", problem)
    return 0


if __name__ == "__main__":
    sys.exit(main())
