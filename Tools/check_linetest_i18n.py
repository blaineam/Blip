#!/usr/bin/env python3
"""Cable Speed Test (Line Test) localization gate.

Every user-facing string the feature can show must exist, translated, in all 8 shipped languages
on every platform that shows it:

  Mac      Blip/Resources/Localizable.xcstrings
  iOS      BlipMobile/Resources/Localizable.xcstrings
  Windows/Linux  desktop/tools/desktop_strings.json (+ the Mac catalog, as gen_strings.py merges)
  Android  android/app/src/main/assets/strings.json (generated from the above)

The set of strings is read from the feature's own source files, so adding a sentence without a
translation fails here instead of shipping half English:

  Swift   String(localized:), Text, Button, Label, TextField, Picker, Toggle, .help, .accessibilityLabel
  Rust    t("…") / tf("…") and every sentence in the linetest core (verdict, notes, errors)
  Kotlin  L.t("…") / L.tf("…")

A translation fails the gate when it is missing, empty, has different placeholders from the
English, or is identical to the English where the text has words in it (brand and technical
tokens — Mbit/s, iperf3, TCP, UDP, USB, Wi-Fi, ms — don't count as words; a few legitimate
cognates are listed in Tools/linetest_i18n_allow.json with the reason).

    python3 Tools/check_linetest_i18n.py            # exit 1 on any problem
    python3 Tools/check_linetest_i18n.py --list     # print the key set per platform
    python3 Tools/check_linetest_i18n.py --self-test  # prove the gate fails on bad rows
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGS = ["de", "es", "fr", "it", "ja", "ko", "pt-BR", "zh-Hans"]
ALLOW = json.loads((ROOT / "Tools/linetest_i18n_allow.json").read_text(encoding="utf-8"))
TOKENS = {t.lower() for t in ALLOW["tokens"]}
SAME_OK = {k: set(v["langs"]) for k, v in ALLOW["identical"].items() if not k.startswith("//")}
NOT_UI = set(ALLOW["notUI"])

SWIFT_FILES = {
    "shared": [
        "Shared/Net/LineQuality/LineQualityVerdict.swift",
        "Shared/Net/LineQuality/LineQualityRunner.swift",
        "Shared/Net/LineQuality/LineLinkProbe.swift",
        "Shared/Net/LineQuality/LineShareCard.swift",
        "Shared/Net/LineQuality/LineWiredInterface.swift",
        "Shared/Net/LineQuality/IPerf3Client.swift",
        "Shared/UI/LineQualityModel.swift",
        "Shared/UI/LineQualityView.swift",
    ],
    "mac": ["Blip/Sources/Views/Panels/LineTestSection.swift"],
}
RUST_FILES = [
    "desktop/crates/core/src/linetest/verdict.rs",
    "desktop/crates/core/src/linetest/mod.rs",
    "desktop/crates/core/src/linetest/card.rs",
    "desktop/crates/core/src/linetest/iperf3.rs",
    "desktop/crates/core/src/linetest/link.rs",
    "desktop/crates/core/src/linetest/sys.rs",
    "desktop/app/src/panels/linetest.rs",
    "desktop/app/src/linecard.rs",
]
KOTLIN_FILES = [
    "android/app/src/main/java/com/blainemiller/blip/line/LineText.kt",
    "android/app/src/main/java/com/blainemiller/blip/line/LineShare.kt",
    "android/app/src/main/java/com/blainemiller/blip/line/LineServer.kt",
    "android/app/src/main/java/com/blainemiller/blip/line/LinkProbe.kt",
    "android/app/src/main/java/com/blainemiller/blip/line/ShareCard.kt",
    "android/app/src/main/java/com/blainemiller/blip/ui/LineScreen.kt",
]

PLACEHOLDER = re.compile(r"%(?:\d+\$)?[-+#0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j|L)?[@dDiuUxXoOfFeEgGaAcCsSp]")
LIT = r'"((?:[^"\\\n]|\\.)*)"'


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


def shape(s):
    """Placeholders reduced to their argument slots, for comparing a translation to its key."""
    out, n = [], 0
    for m in PLACEHOLDER.finditer(s):
        pos = re.match(r"%(\d+)\$", m.group(0))
        n += 1
        out.append((int(pos.group(1)) if pos else n, m.group(0)[-1] in "@sS"))
    return sorted(out)


def has_words(s):
    """True when the text still says something once placeholders, numbers, punctuation and the
    allow-listed brand/technical tokens are removed."""
    t = PLACEHOLDER.sub(" ", s)
    t = re.sub(r"\{[^}]*\}", " ", t)
    words = re.findall(r"[^\W\d_]+", t)
    return any(w.lower() not in TOKENS for w in words)


# ---------------------------------------------------------------- catalogs


def apple_catalog(rel):
    data = json.loads(read(rel))["strings"]
    out = {}
    for key, entry in data.items():
        if entry.get("shouldTranslate") is False:
            continue
        row = {}
        for lang in LANGS:
            loc = entry.get("localizations", {}).get(lang, {})
            unit = loc.get("stringUnit")
            if unit and unit.get("state") in ("translated", None, "needs_review"):
                row[lang] = unit.get("value", "")
            else:
                row[lang] = ""
        out[key] = row
    return out


def flat_catalog(rel):
    out = {}
    for key, tr in json.loads(read(rel)).items():
        if key.startswith("//"):
            continue
        out[key] = {lang: tr.get(lang, "") for lang in LANGS}
    return out


def android_catalog():
    data = json.loads(read("android/app/src/main/assets/strings.json"))
    langs = data["langs"]
    return {k: dict(zip(langs, row)) for k, row in data["strings"].items()}


# ------------------------------------------------------------- extraction


def swift_key(lit):
    """A Swift string literal as its catalog key: \\(x) interpolations become %@ (the catalog
    spells them %@/%lld/%lf by type, so keys are compared by placeholder *position* only)."""
    out, i = "", 0
    while i < len(lit):
        if lit.startswith("\\(", i):
            depth, j = 1, i + 2
            while j < len(lit) and depth:
                depth += (lit[j] == "(") - (lit[j] == ")")
                j += 1
            out += "%@"
            i = j
            continue
        out += lit[i]
        i += 1
    return out.replace("\\n", "\n").replace('\\"', '"').replace("\\'", "'")


def norm(key):
    """Placeholders (any type or position) collapse to one marker; a literal percent sign is
    written %% in a catalog but may be a bare % in a Swift interpolated literal, so both meet."""
    return re.sub(r"%%|(?:%(?:\d+\$)?[-+#0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j|L)?[@dDiuUxXoOfFeEgGaAcCsSp])|%", lambda m: "\0" if m.group(0) in ("%%", "%") else "%", key)


SWIFT_CALLS = re.compile(
    r"(?:String\(localized:\s*|tile\(|Text\(|Button\(|Label\(|TextField\(|Picker\(|Toggle\(|Section\(|\.help\(|\.accessibilityLabel\(|"
    r"\.navigationTitle\(|\.confirmationDialog\(|LocalizedStringKey\()\s*(?=\")"
)


def swift_literal_at(src, i):
    """The raw text of the Swift string literal starting at src[i] == '"', interpolations (which
    may contain their own quoted strings) included; and the index after it."""
    assert src[i] == '"'
    j, out = i + 1, ""
    while j < len(src):
        c = src[j]
        if c == "\\" and src.startswith("\\(", j):
            depth, k = 1, j + 2
            while k < len(src) and depth:
                if src[k] == '"':  # a nested literal inside the interpolation
                    _, k = swift_literal_at(src, k)
                    continue
                depth += (src[k] == "(") - (src[k] == ")")
                k += 1
            out += src[j:k]
            j = k
            continue
        if c == "\\":
            out += src[j:j + 2]
            j += 2
            continue
        if c == '"':
            return out, j + 1
        out += c
        j += 1
    return out, j


def mac_only_spans(src):
    """Character ranges inside `#if os(macOS)` (up to its #else/#endif): iOS never shows them."""
    spans, stack, pos = [], [], 0
    for line in src.splitlines(keepends=True):
        t = line.strip()
        if t.startswith("#if"):
            stack.append((pos, t.startswith("#if os(macOS)")))
        elif t.startswith("#else") and stack and stack[-1][1]:
            spans.append((stack[-1][0], pos))
            stack[-1] = (pos, False)
        elif t.startswith("#endif") and stack:
            start, mac = stack.pop()
            if mac:
                spans.append((start, pos))
        pos += len(line)
    return spans


def swift_keys(files):
    """{key: (file, macOnly)}"""
    keys = {}
    for rel in files:
        src = read(rel)
        spans = mac_only_spans(src)
        for m in SWIFT_CALLS.finditer(src):
            lit, _ = swift_literal_at(src, m.end())
            k = swift_key(lit)
            if k and re.search(r"[A-Za-z]{2}", k) and k not in NOT_UI:
                only = any(a <= m.start() < b for a, b in spans)
                prev = keys.get(k)
                keys[k] = (rel, only and (prev is None or prev[1]))
    return keys


def rust_body(rel):
    s = read(rel)
    cut = s.find("#[cfg(test)]")
    return s if cut < 0 else s[:cut]


def unescape_rust(lit):
    return lit.replace("\\n", "\n").replace('\\"', '"').replace("\\'", "'").replace("\\\\", "\\")


def rust_keys(files):
    keys = {}
    for rel in files:
        body = rust_body(rel)
        # Skip doc/line comments so prose about the feature isn't read as UI text.
        body = re.sub(r"^\s*//.*$", "", body, flags=re.M)
        for m in re.finditer(LIT, body):
            k = unescape_rust(m.group(1))
            if k in NOT_UI or not re.search(r"[A-Za-z]{2}", k):
                continue
            # A sentence: starts uppercase (or %), has a space, isn't an identifier/code/path.
            if " " not in k and "…" not in k and not k.startswith("%"):
                if not re.fullmatch(r"[A-Z][a-z]+", k) or k in NOT_UI:
                    continue
            if re.match(r"[a-z_.]+\.[a-z_.]+$", k) or k.startswith(("http", "-", "/")):
                continue
            keys.setdefault(k, rel)
    return keys


def kotlin_keys(files):
    keys = {}
    for rel in files:
        for m in re.finditer(r"(?<![\w.])(?:L\.)?tf?\(\s*" + LIT, read(rel)):
            k = m.group(1).replace("\\n", "\n").replace('\\"', '"').replace("\\$", "$")
            if k not in NOT_UI:
                keys.setdefault(k, rel)
    return keys


# ------------------------------------------------------------------ checks


def check_row(platform, key, src, row, problems):
    if not has_words(key):
        return  # units, separators and format strings: nothing to translate

    def bad(msg):
        problems.append(f"[{platform}] {key!r} ({src}): {msg}")

    if row is None:
        bad("no translations at all")
        return
    for lang in LANGS:
        tr = row.get(lang, "")
        if not tr.strip():
            bad(f"{lang} is missing")
            continue
        if shape(tr) != shape(key) and norm(tr).count("%") != norm(key).count("%"):
            bad(f"{lang} placeholders differ: {tr!r}")
        if tr == key and has_words(key) and lang not in SAME_OK.get(key, set()):
            bad(f"{lang} is still English")


def lookup(cat, key, by_norm):
    if key in cat:
        return cat[key]
    return by_norm.get(norm(key))


def self_test():
    """The gate must fail for each way a translation can be wrong; proves it isn't vacuous."""
    ok = {l: "Übersetzt %@" for l in LANGS}
    cases = {
        "missing language": ({**ok, "ja": ""}, "ja is missing"),
        "still English": ({**ok, "fr": "Hello there %@"}, "fr is still English"),
        "placeholders differ": ({**ok, "es": "Traducido"}, "es placeholders differ"),
        "no row at all": (None, "no translations at all"),
    }
    failures = []
    for name, (row, want) in cases.items():
        probs = []
        check_row("T", "Hello there %@", "x", row, probs)
        if not any(want in p for p in probs):
            failures.append(f"{name}: expected {want!r}, got {probs}")
    probs = []
    check_row("T", "Hello there %@", "x", ok, probs)
    if probs:
        failures.append(f"a good row was rejected: {probs}")
    probs = []
    check_row("T", "%1$@ Mbit/s TCP", "x", {l: "%1$@ Mbit/s TCP" for l in LANGS}, probs)
    if probs:
        failures.append(f"a tokens-only string was rejected: {probs}")
    print("\n".join(failures) if failures else "self-test: the gate catches missing, English and mismatched translations.")
    return 1 if failures else 0


def main():
    if "--self-test" in sys.argv:
        return self_test()
    listing = "--list" in sys.argv
    mac = apple_catalog("Blip/Resources/Localizable.xcstrings")
    ios = apple_catalog("BlipMobile/Resources/Localizable.xcstrings")
    desktop_own = flat_catalog("desktop/tools/desktop_strings.json")
    desktop = {**mac, **desktop_own}
    android = android_catalog()

    def index(cat):
        out = {}
        for k, v in cat.items():
            out.setdefault(norm(k), v)
        return out

    mac_n, ios_n = index(mac), index(ios)

    problems = []
    shared = swift_keys(SWIFT_FILES["shared"])
    mac_only = swift_keys(SWIFT_FILES["mac"])
    rust = rust_keys(RUST_FILES)
    kotlin = kotlin_keys(KOTLIN_FILES)

    if listing:
        for name, ks in (("swift shared", shared), ("swift mac", mac_only), ("rust", rust), ("kotlin", kotlin)):
            print(f"== {name}: {len(ks)}")
            for k, f in sorted(ks.items()):
                print("  ", repr(k), (f[0] if isinstance(f, tuple) else f).split("/")[-1])
        return 0

    for k, (f, only_mac) in sorted(shared.items()):
        check_row("Mac", k, f, lookup(mac, k, mac_n), problems)
        if not only_mac:
            check_row("iOS", k, f, lookup(ios, k, ios_n), problems)
    for k, (f, _) in sorted(mac_only.items()):
        check_row("Mac", k, f, lookup(mac, k, mac_n), problems)
    for k, f in sorted(rust.items()):
        check_row("Windows/Linux", k, f, desktop.get(k), problems)
    for k, f in sorted(kotlin.items()):
        check_row("Android", k, f, android.get(k), problems)
    # Anything the Rust core can say reaches Android through the bridge's localized report, so the
    # Rust sentences must also be in the Android table.
    for k, f in sorted(rust.items()):
        if not has_words(k):
            continue
        if k in android:
            check_row("Android(core)", k, f, android.get(k), problems)
        else:
            problems.append(f"[Android(core)] {k!r} ({f}): not in android strings.json (run android/tools/gen_strings.py)")

    total = len(shared) + len(mac_only) + len(rust) + len(kotlin)
    if problems:
        print(f"Line Test localization: {len(problems)} problem(s) across {total} strings\n")
        print("\n".join(problems))
        return 1
    print(f"Line Test localization: {total} strings × {len(LANGS)} languages, all translated.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
