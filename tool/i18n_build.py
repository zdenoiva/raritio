#!/usr/bin/env python3
"""Merges translated chunks (tool/i18n_out) into the runtime catalogs:

  assets/i18n/en.json, de.json, cs.json     - used by Flutter (tr())
  assets/web_assets/i18n_catalog.js         - used by the WebView (RaritioI18n)

Usage: python tool/i18n_build.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHUNK_DIR = ROOT / "tool" / "i18n_chunks"
OUT_DIR = ROOT / "tool" / "i18n_out"
ASSET_DIR = ROOT / "assets" / "i18n"
WEB_CATALOG = ROOT / "assets" / "web_assets" / "i18n_catalog.js"
OVERRIDES = ROOT / "tool" / "i18n_overrides.json"
LANGS = ("en", "de", "cs")


def main():
    chunks = sorted(CHUNK_DIR.glob("chunk_*.json"), key=lambda p: int(p.stem.split("_")[1]))
    if not chunks:
        print("No chunks found")
        sys.exit(1)

    catalogs = {lang: {} for lang in LANGS}
    missing_ids = []
    problems = []

    for chunk_path in chunks:
        number = chunk_path.stem.split("_")[1]
        items = json.loads(chunk_path.read_text(encoding="utf-8"))
        for lang in LANGS:
            out_path = OUT_DIR / f"chunk_{number}_{lang}.json"
            if not out_path.exists():
                missing_ids.append(f"{chunk_path.name}:{lang} (file missing)")
                continue
            data = json.loads(out_path.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                problems.append(f"{out_path.name}: not an object")
                continue
            for item in items:
                key = item["sk"]
                value = data.get(item["id"])
                if value is None:
                    missing_ids.append(f"{out_path.name}:{item['id']} ({item['sk'][:50]})")
                    continue
                if isinstance(value, dict):
                    value = {str(k): str(v).strip() for k, v in value.items() if str(v).strip()}
                    if "other" not in value:
                        problems.append(f"{out_path.name}:{item['id']} plural without 'other'")
                        continue
                elif isinstance(value, str):
                    value = value.strip()
                    if not value:
                        problems.append(f"{out_path.name}:{item['id']} empty")
                        continue
                else:
                    problems.append(f"{out_path.name}:{item['id']} bad value type")
                    continue
                catalogs[lang][key] = value

    # Hand-written additions / corrections (language settings, new features…).
    if OVERRIDES.exists():
        overrides = json.loads(OVERRIDES.read_text(encoding="utf-8"))
        for key, langs in overrides.items():
            for lang in LANGS:
                if lang in langs:
                    catalogs[lang][key] = langs[lang]

    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    for lang in LANGS:
        ordered = {key: catalogs[lang][key] for key in sorted(catalogs[lang], key=str.lower)}
        (ASSET_DIR / f"{lang}.json").write_text(
            json.dumps(ordered, ensure_ascii=False, indent=1), encoding="utf-8"
        )

    WEB_CATALOG.write_text(
        "window.RARITIO_I18N = " + json.dumps(catalogs, ensure_ascii=False) + ";\n",
        encoding="utf-8",
    )

    print(f"chunks: {len(chunks)}")
    for lang in LANGS:
        print(f"  {lang}: {len(catalogs[lang])} strings")
    if missing_ids:
        print(f"MISSING ({len(missing_ids)}):")
        for entry in missing_ids[:30]:
            print("  ", entry)
    if problems:
        print(f"PROBLEMS ({len(problems)}):")
        for entry in problems[:30]:
            print("  ", entry)
    return 1 if problems or missing_ids else 0


if __name__ == "__main__":
    sys.exit(main())
