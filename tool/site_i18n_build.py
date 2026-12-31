#!/usr/bin/env python3
"""Builds the localized website pages (docs/en, docs/de, docs/cs) from the
Slovak root page docs/index.html and the translations in tool/site_i18n_out.

Usage: python tool/site_i18n_build.py
"""
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
SRC = DOCS / "index.html"
CAND = ROOT / "tool" / "site_candidates.json"
OUT = ROOT / "tool" / "site_i18n_out"
LANGS = ("en", "de", "cs")
OK_MISSING = {"SK", "EN", "DE", "CS", "width=device-width, initial-scale=1.0, viewport-fit=cover"}

# Strings used by the inline invite/download script (not part of the HTML).
SITE_T = {
    "en": {
        "locale": "en-US",
        "versionPrefix": "version ",
        "versionFallback": "latest version on GitHub",
        "inviteTagFriend": "Friend",
        "inviteTagShare": "Shared binder",
        "inviteTagReceive": "Received binder",
        "inviteTitleFriend": "A friend invited you to Raritio",
        "inviteTitleShare": "A friend shared a binder with you",
        "inviteTitleReceive": "A friend sent you a binder",
        "inviteNoteReceive": "After installing, come back to this page and tap \u201eOpen in Raritio\u201c \u2014 the binder will be added to your binders.",
        "copyLabel": "Copy",
        "copiedLabel": "Copied",
        "copyManualLabel": "Select the code manually",
        "downloads": {"one": "download", "other": "downloads"},
    },
    "de": {
        "locale": "de-DE",
        "versionPrefix": "Version ",
        "versionFallback": "neueste Version auf GitHub",
        "inviteTagFriend": "Freund",
        "inviteTagShare": "Geteilter Binder",
        "inviteTagReceive": "Erhaltener Binder",
        "inviteTitleFriend": "Ein Freund hat dich zu Raritio eingeladen",
        "inviteTitleShare": "Ein Freund teilt einen Binder mit dir",
        "inviteTitleReceive": "Ein Freund hat dir einen Binder geschickt",
        "inviteNoteReceive": "Kehre nach der Installation zu dieser Seite zur\u00fcck und tippe auf \u201eIn Raritio \u00f6ffnen\u201c \u2014 der Binder wird zu deinen Bindern hinzugef\u00fcgt.",
        "copyLabel": "Kopieren",
        "copiedLabel": "Kopiert",
        "copyManualLabel": "Code manuell markieren",
        "downloads": {"one": "Download", "other": "Downloads"},
    },
    "cs": {
        "locale": "cs-CZ",
        "versionPrefix": "verze ",
        "versionFallback": "nejnov\u011bj\u0161\u00ed verze na GitHubu",
        "inviteTagFriend": "Kamar\u00e1d",
        "inviteTagShare": "Sd\u00edlen\u00fd bal\u00edk",
        "inviteTagReceive": "P\u0159ijat\u00fd bal\u00edk",
        "inviteTitleFriend": "Kamar\u00e1d t\u011b pozval do Raritia",
        "inviteTitleShare": "Kamar\u00e1d s tebou sd\u00edl\u00ed bal\u00edk",
        "inviteTitleReceive": "Kamar\u00e1d ti poslal bal\u00edk",
        "inviteNoteReceive": "Po instalaci se vra\u0165 na tuto str\u00e1nku a klepni na \u201eOtev\u0159\u00edt v Rari\u0165iu\u201c \u2014 bal\u00edk se p\u0159id\u00e1 mezi tv\u00e9 bal\u00edky.",
        "copyLabel": "Kop\u00edrovat",
        "copiedLabel": "Zkop\u00edrov\u00e1no",
        "copyManualLabel": "Ozna\u010d k\u00f3d ru\u010dn\u011b",
        "downloads": {"one": "sta\u017een\u00ed", "few": "sta\u017een\u00ed", "other": "sta\u017een\u00ed"},
    },
}

ATTR_RE = re.compile(r'\b(alt|title|placeholder|aria-label|content)="([^"]*)"')
SCRIPT_SPLIT = re.compile(r"(<(?:script|style)\b[^>]*>.*?</(?:script|style)>)", re.S | re.I)
LANGSWITCH_RE = re.compile(r'<span class="lang-switch"[^>]*>.*?</span>', re.S)


def norm(text: str) -> str:
    return re.sub(r"\s+", " ", html.unescape(text)).strip()


def load_translations():
    keys = json.loads(CAND.read_text(encoding="utf-8"))
    result = {lang: {} for lang in LANGS}
    missing = []
    for lang in LANGS:
        for part in (1, 2):
            f = OUT / f"part_{part}_{lang}.json"
            if not f.exists():
                missing.append(str(f))
                continue
            data = json.loads(f.read_text(encoding="utf-8"))
            for key in keys:
                if key in data and isinstance(data[key], str):
                    result[lang][key] = data[key].strip()
    if missing:
        print("Missing translation files:", missing)
        sys.exit(1)
    report = {}
    for lang in LANGS:
        report[lang] = [k for k in keys if k not in result[lang] and k not in OK_MISSING]
    return keys, result, report


def translate_fragment(text: str, table: dict) -> str:
    key = norm(text)
    if key in table and table[key]:
        return table[key]
    return None


def translate_markup(markup: str, table: dict) -> str:
    def text_sub(m):
        raw = m.group(1)
        if not raw.strip():
            return m.group(0)
        value = translate_fragment(raw, table)
        if value is None:
            return m.group(0)
        lead = raw[: len(raw) - len(raw.lstrip())]
        trail = raw[len(raw.rstrip()) :]
        return ">" + lead + html.escape(value, quote=False) + trail + "<"

    markup = re.sub(r">([^<>]+)<", text_sub, markup)

    def attr_sub(m):
        attr, raw = m.group(1), m.group(2)
        value = translate_fragment(raw, table)
        if value is None:
            return m.group(0)
        return f'{attr}="{html.escape(value, quote=True)}"'

    return ATTR_RE.sub(attr_sub, markup)


def lang_switch(lang: str, on_subpage: bool, label: str) -> str:
    def href(code: str) -> str:
        if on_subpage:
            if code == "sk":
                return "../"
            return "./" if code == lang else f"../{code}/"
        return "./" if code == "sk" else f"{code}/"

    links = []
    for code, text in (("sk", "SK"), ("en", "EN"), ("de", "DE"), ("cs", "CS")):
        cls = ' class="active"' if code == lang else ""
        links.append(
            f'<a href="{href(code)}"{cls} lang="{code}" hreflang="{code}">{text}</a>'
        )
    return (
        f'<span class="lang-switch" aria-label="{html.escape(label, quote=True)}">'
        + "".join(links)
        + "</span>"
    )


def rewrite_paths(markup: str) -> str:
    def sub(m):
        prefix, value = m.group(1), m.group(2)
        if value.startswith(("http://", "https://", "#", "mailto:", "data:", "../")):
            return m.group(0)
        if value == "./":
            return f"{prefix}../{m.group(3)}"
        if value.startswith("./"):
            return f"{prefix}../{value[2:]}{m.group(3)}"
        return f"{prefix}../{value}{m.group(3)}"

    return re.sub(r'(\b(?:href|src|srcset)=")([^"]+)(")', sub, markup)


def build_page(lang: str, src: str, table: dict, extra: dict) -> str:
    page = src
    page = page.replace('<html lang="sk">', f'<html lang="{lang}">', 1)
    # Relative assets and links live one directory up from /en/, /de/, /cs/.
    page = rewrite_paths(page)
    label = table.get("Jazyk") or "Jazyk"
    page = LANGSWITCH_RE.sub(lambda _m: lang_switch(lang, True, label), page, count=1)

    parts = SCRIPT_SPLIT.split(page)
    translated = []
    for part in parts:
        if part.startswith("<script") or part.startswith("<style"):
            translated.append(part)
        else:
            translated.append(translate_markup(part, table))
    page = "".join(translated)

    # The version badge starts as "verzia <version>" and is localized with the
    # language-specific prefix (the number itself is replaced at runtime).
    page = re.sub(
        r'(<span class="badge" id="version">)verzia ([^<]+)(</span>)',
        lambda m: f"{m.group(1)}{extra['versionPrefix']}{m.group(2)}{m.group(3)}",
        page,
        count=1,
    )

    site_t = json.dumps(extra, ensure_ascii=False)
    page = page.replace(
        "<script>\n  const SITE = window.SITE_T || {",
        f"<script>window.SITE_T = {site_t};</script>\n<script>\n  const SITE = window.SITE_T || {{",
        1,
    )
    return page


def main():
    keys, result, report = load_translations()
    src = SRC.read_text(encoding="utf-8")
    bad = False
    for lang in LANGS:
        missing = report[lang]
        if missing:
            bad = True
            print(f"{lang}: missing {len(missing)} keys:")
            for key in missing[:15]:
                print("   ", key[:90])
    if bad:
        sys.exit(1)
    for lang in LANGS:
        out_dir = DOCS / lang
        out_dir.mkdir(parents=True, exist_ok=True)
        page = build_page(lang, src, result[lang], SITE_T[lang])
        (out_dir / "index.html").write_text(page, encoding="utf-8")
        print(f"wrote docs/{lang}/index.html ({len(page)} bytes)")

    # The language label of the root page is Slovak by definition; keep the
    # root page untouched (it already contains "Jazyk").
    print("done")


if __name__ == "__main__":
    main()
