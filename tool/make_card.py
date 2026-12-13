"""Builds the printable Raritio business cards.

Outputs (docs/):
  karticka.html        one 55 x 85 mm card, no bleed
  karticka-sheet.html  A4 sheet with 9 cards, 2 mm bleed and crop marks

Run: python tool/make_card.py
Both files embed the QR code inline, so they are self-contained.
"""

import re
from pathlib import Path

import segno

DOWNLOAD_URL = 'https://github.com/zdenoiva/raritio/releases/latest'
CARD_W = 55.0
CARD_H = 85.0
BLEED = 2.0
GUTTER = 4.0
COLS = 3
ROWS = 3

CARD_STYLE = """
  .card {
    position: relative;
    width: 55mm;
    height: 85mm;
    overflow: hidden;
    padding: 3.4mm 4.2mm 3.2mm;
    display: flex;
    flex-direction: column;
    align-items: center;
    text-align: center;
    color: #f8fafc;
    background:
      radial-gradient(38mm 30mm at 50% -6%, rgba(59, 130, 246, 0.45), rgba(59, 130, 246, 0) 70%),
      radial-gradient(42mm 36mm at 108% 108%, rgba(139, 92, 246, 0.38), rgba(139, 92, 246, 0) 70%),
      linear-gradient(160deg, #0b1220 0%, #07080d 55%, #0a0713 100%);
  }
  .card.bleed {
    width: 59mm;
    height: 89mm;
    padding: 5.4mm 6.2mm 5.2mm;
  }
  .card::before {
    content: '';
    position: absolute;
    inset: 2.2mm;
    border: 0.22mm solid rgba(245, 214, 123, 0.32);
    border-radius: 2.2mm;
    pointer-events: none;
  }
  .card.bleed::before { inset: 4.2mm; }
  .card::after {
    content: '';
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 0.4mm;
    background: linear-gradient(90deg, transparent, rgba(96, 165, 250, 0.9), rgba(167, 139, 250, 0.9), transparent);
  }
  .card.bleed::after { top: 2mm; }
  .icon {
    width: 14.6mm;
    height: 14.6mm;
    border-radius: 3.4mm;
    box-shadow: 0 0 5mm rgba(99, 102, 241, 0.55);
    position: relative;
    z-index: 1;
  }
  .name {
    margin-top: 1.2mm;
    font-size: 5.1mm;
    font-weight: 800;
    letter-spacing: 0.85mm;
    line-height: 1;
  }
  .tagline-main {
    margin-top: 1mm;
    font-size: 2.5mm;
    font-weight: 800;
    line-height: 1.35;
    color: #f1f5ff;
    letter-spacing: 0.02mm;
  }
  .tagline-sub {
    margin-top: 0.2mm;
    font-size: 1.9mm;
    line-height: 1.45;
    color: #aebbd8;
  }
  .qr {
    margin-top: 2.4mm;
    width: 31mm;
    height: 31mm;
    padding: 3mm;
    background: #ffffff;
    border-radius: 2.4mm;
    box-shadow: 0 0.6mm 2.6mm rgba(0, 0, 0, 0.45);
  }
  .qr svg { width: 100%; height: 100%; display: block; shape-rendering: crispEdges; }
  .scan {
    margin-top: 1.6mm;
    font-size: 2.1mm;
    font-weight: 700;
    letter-spacing: 0.1mm;
  }
  .url {
    margin-top: 0.6mm;
    font-size: 1.7mm;
    color: #8b98b4;
  }
  .spacer { flex: 1 1 auto; min-height: 1mm; }
  .claim {
    font-size: 1.9mm;
    font-weight: 800;
    letter-spacing: 0.24mm;
    line-height: 1.45;
    color: #f5d67b;
    text-transform: uppercase;
  }
  .place {
    margin-top: 0.9mm;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 0.7mm;
    font-size: 2mm;
    color: #cbd5e1;
  }
  .place svg { width: 2.2mm; height: 2.2mm; color: #f5d67b; }
"""

CARD_BODY = """    <img class="icon" src="icon.png" alt="Raritio">
    <div class="name">RARITIO</div>
    <div class="tagline-main">Zbierka Pokémon a MTG kariet</div>
    <div class="tagline-sub">skenovanie, ceny a zdieľanie s kamošmi</div>
    <div class="qr">
__QR__
    </div>
    <div class="scan">Naskenuj a stiahni pre Android</div>
    <div class="url">github.com/zdenoiva/raritio</div>
    <div class="spacer"></div>
    <div class="claim">Prvá slovenská appka<br>na skenovanie kariet</div>
    <div class="place">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
        <path d="M12 21s-6-5.2-6-10a6 6 0 1 1 12 0c0 4.8-6 10-6 10z"/>
        <circle cx="12" cy="11" r="2.2"/>
      </svg>
      <span>Vyvinuté v Prievidzi</span>
    </div>"""


def qr_markup() -> str:
    qr = segno.make(DOWNLOAD_URL, error='m')
    svg = qr.svg_inline(scale=1, dark='#0b0f19', light=None, border=0)
    # segno omits the viewBox, which would keep the QR at its 33 px size inside
    # the white panel. Make it scale to the panel instead.
    return re.sub(
        r'<svg width="(\d+)" height="(\d+)"',
        r'<svg viewBox="0 0 \1 \2" width="100%" height="100%"',
        svg,
        count=1,
    )


def card(bleed: bool, qr: str) -> str:
    css = 'card bleed' if bleed else 'card'
    return f'<div class="{css}">\n{CARD_BODY.replace("__QR__", qr)}\n</div>'


def single_page(qr: str) -> str:
    return f"""<!DOCTYPE html>
<html lang="sk">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Raritio – vizitka</title>
<style>
  @page {{ size: 55mm 85mm; margin: 0; }}
  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html, body {{ width: 55mm; height: 85mm; }}
  body {{
    background: #07080d;
    font-family: 'Segoe UI', system-ui, -apple-system, Roboto, sans-serif;
    -webkit-print-color-adjust: exact;
    print-color-adjust: exact;
  }}
{CARD_STYLE}
</style>
</head>
<body>
{card(False, qr)}
</body>
</html>
"""


def crop_marks() -> str:
    """Crop marks around the sheet edges for every trim line."""
    width = CARD_W + 2 * BLEED
    height = CARD_H + 2 * BLEED
    grid_w = COLS * width + (COLS - 1) * GUTTER
    grid_h = ROWS * height + (ROWS - 1) * GUTTER
    left = (210 - grid_w) / 2
    top = (297 - grid_h) / 2

    xs = []
    ys = []
    for col in range(COLS):
        slot_x = left + col * (width + GUTTER)
        xs.extend([slot_x + BLEED, slot_x + BLEED + CARD_W])
    for row in range(ROWS):
        slot_y = top + row * (height + GUTTER)
        ys.extend([slot_y + BLEED, slot_y + BLEED + CARD_H])

    trim_top = top + BLEED
    trim_bottom = top + grid_h - BLEED
    trim_left = left + BLEED
    trim_right = left + grid_w - BLEED

    marks = []
    for x in xs:
        marks.append((x, trim_top - 6, x, trim_top - 3))
        marks.append((x, trim_bottom + 3, x, trim_bottom + 6))
    for y in ys:
        marks.append((trim_left - 6, y, trim_left - 3, y))
        marks.append((trim_right + 3, y, trim_right + 6, y))
    return '\n'.join(
        f'      <line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"/>'
        for x1, y1, x2, y2 in marks
    )


def sheet_page(qr: str) -> str:
    width = CARD_W + 2 * BLEED
    height = CARD_H + 2 * BLEED
    grid_w = COLS * width + (COLS - 1) * GUTTER
    grid_h = ROWS * height + (ROWS - 1) * GUTTER
    left = (210 - grid_w) / 2
    top = (297 - grid_h) / 2

    slots = []
    for row in range(ROWS):
        for col in range(COLS):
            x = left + col * (width + GUTTER)
            y = top + row * (height + GUTTER)
            slots.append(
                f'    <div class="slot" style="left:{x:.3f}mm;top:{y:.3f}mm">\n'
                f'{card(True, qr)}\n'
                f'    </div>'
            )

    return f"""<!DOCTYPE html>
<html lang="sk">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Raritio – vizitky A4</title>
<style>
  @page {{ size: A4; margin: 0; }}
  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  html, body {{ width: 210mm; height: 297mm; }}
  body {{
    background: #ffffff;
    font-family: 'Segoe UI', system-ui, -apple-system, Roboto, sans-serif;
    -webkit-print-color-adjust: exact;
    print-color-adjust: exact;
  }}
  .sheet {{ position: relative; width: 210mm; height: 297mm; background: #ffffff; }}
  .slot {{ position: absolute; width: {width}mm; height: {height}mm; }}
  .slot .card {{ position: absolute; inset: 0; box-shadow: none; }}
  .marks {{ position: absolute; inset: 0; width: 210mm; height: 297mm; overflow: visible; }}
  .marks line {{ stroke: #111111; stroke-width: 0.15mm; }}
  .slug {{
    position: absolute;
    left: 0;
    right: 0;
    bottom: 2.4mm;
    text-align: center;
    font-size: 2.1mm;
    letter-spacing: 0.05mm;
    color: #8a94a6;
  }}
{CARD_STYLE}
</style>
</head>
<body>
  <div class="sheet">
{chr(10).join(slots)}
    <svg class="marks" viewBox="0 0 210 297" aria-hidden="true">
{crop_marks()}
    </svg>
    <div class="slug">Raritio · vizitky 55 × 85 mm · 9 ks · orez 2 mm</div>
  </div>
</body>
</html>
"""


def main() -> None:
    qr = qr_markup()
    single = Path('docs/karticka.html')
    sheet = Path('docs/karticka-sheet.html')
    single.write_text(single_page(qr), encoding='utf-8', newline='\n')
    sheet.write_text(sheet_page(qr), encoding='utf-8', newline='\n')
    print(f'wrote {single} ({single.stat().st_size} bytes)')
    print(f'wrote {sheet} ({sheet.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
