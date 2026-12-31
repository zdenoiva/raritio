#!/usr/bin/env python3
"""Extracts translatable text segments from docs/index.html for the English,
German and Czech versions of the website."""
import html
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "docs" / "index.html"
OUT = ROOT / "tool" / "site_candidates.json"


def strip_blocks(src: str) -> str:
    return re.sub(r"<(script|style)\b[^>]*>.*?</\1>", lambda m: " " * len(m.group(0)), src, flags=re.S | re.I)


def main():
    src = SRC.read_text(encoding="utf-8")
    masked = strip_blocks(src)
    keys = []

    def add(value: str):
        value = html.unescape(value)
        norm = re.sub(r"\s+", " ", value).strip()
        if len(norm) < 2 or not re.search(r"[A-Za-zÁ-ž]{2,}", norm):
            return
        if norm not in keys:
            keys.append(norm)

    for m in re.finditer(r">([^<>]+)<", masked):
        add(m.group(1))
    for m in re.finditer(r'\b(?:alt|title|placeholder|aria-label|content)="([^"]*)"', masked):
        add(m.group(1))

    OUT.write_text(json.dumps(keys, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{len(keys)} segments -> {OUT}")
    for k in keys[:25]:
        print("  ", k[:100])


if __name__ == "__main__":
    main()
