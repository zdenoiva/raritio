#!/usr/bin/env python3
"""Extracts user-facing Slovak strings for the translation catalog.

Output: tool/i18n_candidates.json with
  {"exact": [...], "patterns": [...]}   (patterns contain {0}, {1} ...)
"""
import html
import json
import re
import sys
from html.parser import HTMLParser
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SK = re.compile(r"[áäčďéíĺľňóôŕšťúýžÁÄČĎÉÍĹĽŇÓÔŔŠŤÚÝŽ]")
WORD = re.compile(r"[A-Za-zÁ-ž]{2,}")

# Exact strings that are clearly code / data / identifiers, not UI copy.
CODE_WORDS = {
    "true", "false", "null", "undefined", "none", "auto", "inherit", "initial",
    "GET", "POST", "HEAD", "PUT", "DELETE", "OPTIONS", "Widget", "BuildContext",
    "String", "Future", "List", "Map", "Set", "Object", "DateTime", "Color",
    "StatelessWidget", "StatefulWidget", "State", "Key", "ValueKey", "Timer",
    "Text", "TextStyle", "Icon", "Icons", "Container", "Column", "Row", "Center",
    "SizedBox", "Padding", "Expanded", "Scaffold", "AppBar", "Navigator",
    "Theme", "ThemeData", "MaterialApp", "Route", "File", "Directory", "Uri",
    "RegExp", "Exception", "Error", "FutureOr", "Stream", "Duration", "Locale",
    "Rect", "Offset", "Size", "EdgeInsets", "BorderRadius", "BoxDecoration",
    "BoxShadow", "Alignment", "MainAxisAlignment", "CrossAxisAlignment",
    "TextAlign", "FontWeight", "TextOverflow", "TextInputType", "TextInputAction",
    "TextEditingController", "FocusNode", "InputDecoration", "OutlineInputBorder",
    "BorderSide", "CircularProgressIndicator", "Now", "TODO", "PIN", "EUR", "USD",
    "CZK", "GBP", "GB", "EN", "DE", "CZ", "SK", "API", "URL", "UUID", "JSON",
    "SQL", "HTTP", "HTTPS", "AI", "PDF", "CSV", "MTG", "TCG", "PTCG", "JP", "US",
    "Holo", "Reverse", "Foil", "Custom", "Rare", "Common", "Uncommon", "Promo",
    "Raritio", "RARITIO", "Pokémon", "Pokemon", "Ximilar", "Cardmarket",
    "PriceCharting", "TCGPlayer", "TCGdex", "Scryfall", "Supabase", "GitHub",
    "Android", "Google", "Apple", "iPhone", "Samsung", "Windows", "Linux",
}
CODE_PUNCT = re.compile(r"[{}<>|\\`]|=>|https?://|www\.|package:|assets/|\.dart\b|\.js\b|\.json\b|\.sql\b|#[0-9a-fA-F]{3,8}\b")
BAD_START = ("package:", "assets/", "http://", "https://", "file://", "data:", "#", "--", "//", "/*", "@", "select ", "insert ", "update ", "delete ", "create ", "alter ", "drop ", "revoke ", "grant ")
CSS_HINTS = ("px", "rgba(", "rgb(", "var(--", "url(", "style=", "class=", "onclick=", "onerror=", "oninput=", "onchange=", "data-", "svg", "path d=", "viewBox", "xmlns", "linearGradient", "stop-color", "stroke", "fill=", "font-family", "font-size", "font-weight", "letter-spacing", "text-decoration", "border-radius", "box-shadow", "background", "display:", "position:", "margin", "padding", "z-index", "overflow", "opacity", "text-transform", "align-items", "justify-content", "flex", "grid", "cursor:", "pointer-events", "white-space", "max-width", "min-width", "min-height", "max-height", "inset", "transform", "translate", "rotate", "scale(", "blur(", "transition", "animation", "@keyframes", "@media", "!important", "calc(", "content:", "visibility", "object-fit", "aspect-ratio", "gap:", "top:", "left:", "right:", "bottom:", "width:", "height:", "color:", "font:", "line-height", "text-align", "vertical-align", "list-style", "user-select", "backdrop-filter", "mask-", "clip-path", "filter:", "mix-blend-mode", "isolation", "overflow-wrap", "word-break", "text-overflow", "text-shadow", "appearance", "outline", "resize", "columns", "float:", "clear:", "direction:", "writing-mode", "scrollbar", "will-change", "contain:", "perspective", "backface", "transform-origin", "stroke-width", "stroke-linecap", "stroke-linejoin", "fill-opacity", "stop-opacity", "offset=", "charset=", "base64", "utf-8", "http-equiv")
JS_CODE_HINTS = ("function", "=>", "document.", "window.", "getElementById", "querySelector", "classList", "addEventListener", "removeEventListener", "localStorage", "postMessage", "setTimeout", "clearTimeout", "requestAnimationFrame", "JSON.", "Object.", "Array.", "String(", "Number(", "Math.", "Promise", "await ", "async ", "return ", "const ", "let ", "var ", "if (", "else", ".map(", ".filter(", ".forEach(", ".push(", ".slice(", ".split(", ".replace(", ".join(", ".length", ".trim(", ".test(", "new ", "typeof ", "console.", "throw ", "catch", "try {", "switch", "case ", "break;", "default:")


DEBUG_HINTS = ("error:", " failed", "invalid ", "exception", "missing ", "payload", "mismatch", "unsupported", "cannot ", "could not", "unable to", "not found", "already ", "timeout", "unexpected", "not implemented", "checkbox", "query", "handler", "callback", "released", "debug")


def looks_like_text(value: str, allow_lowercase: bool = False) -> bool:
    v = value.strip()
    if len(v) < 2 or len(v) > 260:
        return False
    if not WORD.search(v):
        return False
    if v in CODE_WORDS:
        return False
    low = v.lower()
    if any(low.startswith(p) for p in BAD_START):
        return False
    if "[" in v or "]" in v or "`" in v or "'" in v or '"' in v:
        return False
    if v.startswith(("?", "“?", "!?", ")", "]", "}")):
        return False
    if v.startswith(",") and not re.match(r",\s+\S", v):
        return False
    if v.endswith((",", ";", "(", "=", "=>", "&&", "||", "+")) and " " not in v:
        return False
    if v.endswith((",", "(", "=", "=>", "&&", "||", "+")):
        return False
    if v.endswith(":") and " " not in v and v[:1].islower():
        return False
    if re.match(r"^[a-z_][A-Za-z0-9_]*\s*:", v):
        return False
    if re.match(r"^[a-z_][A-Za-z0-9_]*:", v):
        return False
    if any(h in low for h in DEBUG_HINTS) and not SK.search(v):
        return False
    if re.fullmatch(r"[a-z][a-z0-9-]*(?: [a-z][a-z0-9-]*)+", v):
        return False
    if re.fullmatch(r"[a-z]+(?:[-_][a-z0-9]+)+", v):
        return False
    if v.startswith(".") or v.startswith("#") or "()" in v:
        return False
    if re.search(r"\b(?:true|false|null)\b", v) and not SK.search(v):
        return False
    if re.search(r"[A-Za-z0-9_]+:\s*[A-Za-z0-9_]+", v) and not SK.search(v):
        return False
    if re.fullmatch(r"[A-Za-z0-9_.\-]+\([^)]*\)?;?", v):
        return False
    if CODE_PUNCT.search(v):
        return False
    if any(h in v for h in CSS_HINTS):
        return False
    if any(h in v for h in JS_CODE_HINTS):
        return False
    if not allow_lowercase and re.fullmatch(r"[a-z0-9_\-]+", v):
        return False
    if re.fullmatch(r"(?:[a-z]+[A-Z][A-Za-z]*|[a-z]+_[a-z_0-9]+|[A-Z][A-Z0-9_]+)", v):
        return False
    # identifiers / paths / data keys
    if re.search(r"[A-Za-z0-9]\.[A-Za-z0-9]", v) and " " not in v and not SK.search(v):
        return False
    if re.fullmatch(r"[\d\s.,:;%+\-–—/()€$£]+", v):
        return False
    return True


def add_candidate(exact: set, patterns: set, text: str, allow_patterns=True, allow_lowercase=False):
    text = html.unescape(text or "").replace("\u00a0", " ").strip()
    if not text:
        return
    if "\n" in text:
        for line in text.splitlines():
            add_candidate(exact, patterns, line, allow_patterns, allow_lowercase)
        return
    text = re.sub(r"[ \t]+", " ", text)
    if not allow_patterns and ("{" in text or "}" in text):
        return
    if "{" in text or "}" in text:
        core = re.sub(r"\{\d+\}", "", text)
        if not re.search(r"[A-Za-zÁ-ž]{2,}", core):
            return
        if not looks_like_text(re.sub(r"\{\d+\}", " X ", core), allow_lowercase):
            return
        if allow_patterns:
            patterns.add(text.strip())
        return
    if looks_like_text(text, allow_lowercase):
        exact.add(text)


SENTENCE_SPLIT = re.compile(r"(?<=[.!?…])\s+(?=[A-ZÁÄČĎÉÍĹĽŇÓÔŔŠŤÚÝŽ„\"'(\[])")


def split_sentences(text: str):
    return [part.strip() for part in SENTENCE_SPLIT.split(text) if part.strip()]


def add_chunk(exact: set, patterns: set, text: str, allow_lowercase: bool = False):
    """Adds a DOM text chunk (or a full plain-text string). Whitespace is
    collapsed like the runtime does, and sentence-level pieces are added too
    so fragments split by inline tags or template expressions are covered."""
    text = html.unescape(text or "").replace("\u00a0", " ")
    text = re.sub(r"\s+", " ", text).strip()
    if not text:
        return
    add_candidate(exact, patterns, text, allow_lowercase=allow_lowercase)
    parts = split_sentences(text)
    if len(parts) > 1:
        for part in parts:
            if part != text:
                add_candidate(exact, patterns, part, allow_lowercase=allow_lowercase)


# ---------------------------------------------------------------------------
# Dart
# ---------------------------------------------------------------------------
def _read_dart_literal(src: str, i: int):
    """Reads one Dart string literal at src[i]. Returns (raw, end, nested)
    where nested holds string literals found inside ${...} interpolations."""
    n = len(src)
    q = src[i]
    triple = src.startswith(q * 3, i)
    delim = q * 3 if triple else q
    j = i + len(delim)
    buf = []
    nested = []
    while j < n:
        if src.startswith(delim, j):
            break
        if src.startswith("${", j):
            depth = 1
            k = j + 2
            expr_start = k
            while k < n and depth > 0:
                ch = src[k]
                if ch in "'\"":
                    _, k, inner = _read_dart_literal(src, k)
                    nested.extend(inner)
                    continue
                if ch == "{":
                    depth += 1
                elif ch == "}":
                    depth -= 1
                k += 1
            expr = src[expr_start : k - 1]
            nested.extend(_scan_dart_strings(expr))
            buf.append("${}")
            j = k
            continue
        ch = src[j]
        if ch == "\\" and j + 1 < n:
            buf.append(src[j : j + 2])
            j += 2
            continue
        buf.append(ch)
        j += 1
    return "".join(buf), j + len(delim), nested


def _skip_dart_space(src: str, i: int):
    n = len(src)
    while i < n:
        if src[i] in " \t\r\n":
            i += 1
        elif src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j + 1
        elif src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
        else:
            break
    return i


def _scan_dart_strings(src: str):
    """Returns raw pseudo-literals for every string literal in src, merging
    adjacent literals and including literals nested in ${...} expressions."""
    results = []
    i = 0
    n = len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            i = n if j < 0 else j
            continue
        if c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if c in "'\"":
            raw, i, nested = _read_dart_literal(src, i)
            all_nested = list(nested)
            while True:
                k = _skip_dart_space(src, i)
                if k < n and src[k] in "'\"":
                    more, i, more_nested = _read_dart_literal(src, k)
                    raw += more
                    all_nested.extend(more_nested)
                else:
                    break
            results.append(raw)
            results.extend(all_nested)
        else:
            i += 1
    return results


def dart_strings(src: str):
    for raw in _scan_dart_strings(src):
        yield raw


def dart_to_pattern(raw: str):
    if "${" not in raw and "$" not in raw:
        return (unescape_dart(raw), None)
    out = []
    k = 0
    i = 0
    n = len(raw)
    interp = False
    while i < n:
        ch = raw[i]
        if ch == "\\":
            if i + 1 < n and raw[i + 1] == "n":
                out.append("\n")
            elif i + 1 < n and raw[i + 1] == "t":
                out.append(" ")
            elif i + 1 < n and raw[i + 1] == r"$":
                out.append("$")
            else:
                out.append(raw[i + 1] if i + 1 < n else "")
            i += 2
            continue
        if ch == "$":
            if i + 1 < n and raw[i + 1] == "{":
                depth = 1
                j = i + 2
                while j < n and depth > 0:
                    if raw[j] == "{":
                        depth += 1
                    elif raw[j] == "}":
                        depth -= 1
                    j += 1
                out.append("{%d}" % k)
                k += 1
                interp = True
                i = j
                continue
            m = re.match(r"\$([A-Za-z_][A-Za-z0-9_]*)", raw[i:])
            if m:
                out.append("{%d}" % k)
                k += 1
                interp = True
                i += m.end()
                continue
        out.append(ch)
        i += 1
    text = "".join(out)
    return (None, text) if interp else (text, None)


def unescape_dart(s: str) -> str:
    return (
        s.replace(r"\n", "\n")
        .replace(r"\t", " ")
        .replace(r"\'", "'")
        .replace(r"\"", '"')
        .replace(r"\$", "$")
        .replace(r"\\", "\\")
    )


# ---------------------------------------------------------------------------
# JS / HTML
# ---------------------------------------------------------------------------
def js_tokens(src: str):
    """Robust JS lexer yielding ('str', value) and ('template', value_with_{n}).
    Handles nested template literals inside ${...}, escaped quotes, comments
    and regex literals (so a quote inside a regex does not desync the scan)."""
    n = len(src)
    i = 0
    last = None
    regex_keywords = {
        "return", "typeof", "instanceof", "in", "of", "new", "delete", "void",
        "throw", "case", "do", "else", "yield", "await",
    }

    def regex_allowed():
        if last is None:
            return True
        kind, value = last
        if kind == "word":
            return value in regex_keywords
        if kind in ("str", "template", "regex"):
            return False
        if kind == "punct":
            return value not in (")", "]", "}", "++", "--")
        return True

    def parse_code(end_on_brace: bool):
        nonlocal i, last
        depth = 0
        while i < n:
            c = src[i]
            if c in " \t\r\n":
                i += 1
                continue
            if src.startswith("//", i):
                j = src.find("\n", i)
                i = n if j < 0 else j
                continue
            if src.startswith("/*", i):
                j = src.find("*/", i + 2)
                i = n if j < 0 else j + 2
                continue
            if c in "'\"":
                q = c
                j = i + 1
                buf = []
                while j < n:
                    ch = src[j]
                    if ch == "\\" and j + 1 < n:
                        nxt = src[j + 1]
                        if nxt == "\n":
                            j += 2
                            continue
                        buf.append(src[j : j + 2])
                        j += 2
                        continue
                    if ch == q or ch == "\n":
                        break
                    buf.append(ch)
                    j += 1
                yield ("str", "".join(buf))
                i = j + 1
                last = ("str", "")
                continue
            if c == "`":
                i += 1
                buf = []
                k = 0
                while i < n:
                    ch = src[i]
                    if ch == "\\" and i + 1 < n:
                        buf.append(src[i : i + 2])
                        i += 2
                        continue
                    if ch == "`":
                        i += 1
                        break
                    if ch == "$" and i + 1 < n and src[i + 1] == "{":
                        buf.append("{%d}" % k)
                        k += 1
                        i += 2
                        yield from parse_code(True)
                        continue
                    buf.append(ch)
                    i += 1
                yield ("template", "".join(buf))
                last = ("template", "")
                continue
            if c == "/" and regex_allowed():
                j = i + 1
                in_class = False
                ok = False
                while j < n:
                    ch = src[j]
                    if ch == "\\" and j + 1 < n:
                        j += 2
                        continue
                    if ch == "\n":
                        break
                    if ch == "[":
                        in_class = True
                    elif ch == "]":
                        in_class = False
                    elif ch == "/" and not in_class:
                        j += 1
                        ok = True
                        break
                    j += 1
                if ok:
                    while j < n and src[j].isalpha():
                        j += 1
                    i = j
                    last = ("regex", "")
                    continue
            if c == "{":
                depth += 1
                i += 1
                last = ("punct", "{")
                continue
            if c == "}":
                if end_on_brace and depth == 0:
                    i += 1
                    return
                if depth > 0:
                    depth -= 1
                i += 1
                last = ("punct", "}")
                continue
            if c.isalnum() or c in "_$":
                j = i + 1
                while j < n and (src[j].isalnum() or src[j] in "_$"):
                    j += 1
                word = src[i:j]
                i = j
                last = ("word", word)
                continue
            # multi-character operators that matter for regex detection
            if src.startswith("++", i) or src.startswith("--", i):
                op = src[i : i + 2]
                i += 2
                last = ("punct", op)
                continue
            i += 1
            last = ("punct", c)

    yield from parse_code(False)


def js_unescape(s: str) -> str:
    s = s.replace("\\n", "\n").replace("\\t", " ").replace("\\'", "'").replace('\\"', '"').replace("\\`", "`").replace("\\$", "$")
    s = re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m.group(1), 16)), s)
    s = re.sub(r"\\x([0-9a-fA-F]{2})", lambda m: chr(int(m.group(1), 16)), s)
    return s


ATTR_RE = re.compile(r'(?:placeholder|title|aria-label|alt)="([^"]+)"')
TAG_RE = re.compile(r"<[^>]+>")


class _TemplateHtmlCollector(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.exact = set()
        self.patterns = set()

    def handle_starttag(self, tag, attrs):
        for k, v in attrs:
            if k in ("placeholder", "title", "aria-label", "alt") and v:
                add_chunk(self.exact, self.patterns, v, allow_lowercase=True)

    def handle_data(self, data):
        add_chunk(self.exact, self.patterns, data, allow_lowercase=True)


def collect_from_js_value(exact: set, patterns: set, val: str):
    if not val:
        return
    if "<" in val and ">" in val:
        hc = _TemplateHtmlCollector()
        try:
            hc.feed(val)
            hc.close()
        except Exception:
            pass
        exact |= hc.exact
        patterns |= hc.patterns
        return
    add_chunk(exact, patterns, val)


class HtmlCollector(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip = 0
        self.exact = set()
        self.patterns = set()

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style"):
            self.skip += 1
        for k, v in attrs:
            if k in ("placeholder", "title", "aria-label", "alt") and v:
                add_chunk(self.exact, self.patterns, v, allow_lowercase=True)

    def handle_endtag(self, tag):
        if tag in ("script", "style") and self.skip > 0:
            self.skip -= 1

    def handle_data(self, data):
        if self.skip == 0:
            add_chunk(self.exact, self.patterns, data, allow_lowercase=True)


def blank_between(src: str, start_marker: str, end_marker: str) -> str:
    """Replaces a non-UI data block (set-name table, demo card fixtures) with
    spaces while keeping newlines, so the JS lexer still scans the rest."""
    start = src.find(start_marker)
    if start < 0:
        return src
    end = src.find(end_marker, start + len(start_marker))
    if end < 0:
        return src
    chunk = src[start:end]
    return src[:start] + re.sub(r"[^\n]", " ", chunk) + src[end:]


def main():
    out_path = ROOT / "tool" / "i18n_candidates.json"
    if "--out" in sys.argv:
        out_path = Path(sys.argv[sys.argv.index("--out") + 1])
    exact, patterns = set(), set()

    # ---- Flutter (Dart) ----
    for p in sorted((ROOT / "lib").rglob("*.dart")):
        src = p.read_text(encoding="utf-8")
        rel = p.relative_to(ROOT / "lib").as_posix()
        ui_file = rel.startswith(("screens/", "widgets/")) or rel in ("main.dart", "utils/notification_text.dart")
        for raw in dart_strings(src):
            text, pattern = dart_to_pattern(raw)
            if pattern is not None:
                if not SK.search(pattern) and not (ui_file and " " in pattern):
                    continue
                add_candidate(exact, patterns, pattern)
            elif text is not None:
                if not SK.search(text) and not ui_file:
                    continue
                add_candidate(exact, patterns, text)

    # ---- WebView HTML ----
    html_src = (ROOT / "assets" / "web_assets" / "index.html").read_text(encoding="utf-8")
    hc = HtmlCollector()
    hc.feed(html_src)
    exact |= hc.exact
    patterns |= hc.patterns

    # ---- WebView JS ----
    for name in ("app.js", "deck_builder.js"):
        src = (ROOT / "assets" / "web_assets" / name).read_text(encoding="utf-8")
        if name == "app.js":
            src = blank_between(src, "const MTG_SET_NAMES_BY_CODE", "const MOVE_KIND_GROUPS")
            src = blank_between(src, "function buildDemoBinderCards()", "function createDemoBinderObject()")
        for kind, raw in js_tokens(src):
            val = js_unescape(raw)
            collect_from_js_value(exact, patterns, val)

    result = {"exact": sorted(exact, key=lambda s: s.lower()), "patterns": sorted(patterns, key=lambda s: s.lower())}
    out_path.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"exact: {len(result['exact'])}  patterns: {len(result['patterns'])} -> {out_path}")


if __name__ == "__main__":
    main()
