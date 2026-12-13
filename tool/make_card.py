"""Builds the printable Raritio business card (55 x 85 mm, portrait).

Run: python tool/make_card.py
Writes docs/karticka.html with an inline QR code so the file is self-contained.
"""

from pathlib import Path

import re

import segno

DOWNLOAD_URL = 'https://github.com/zdenoiva/raritio/releases/latest'
OUT = Path('docs/karticka.html')

qr = segno.make(DOWNLOAD_URL, error='m')
qr_svg = qr.svg_inline(scale=1, dark='#0b0f19', light=None, border=0)
# segno omits the viewBox, which would keep the QR at its 33 px size inside the
# card. Make it scale to the white panel instead.
qr_svg = re.sub(
    r'<svg width="(\d+)" height="(\d+)"',
    r'<svg viewBox="0 0 \1 \2" width="100%" height="100%"',
    qr_svg,
    count=1,
)

TEMPLATE = """<!DOCTYPE html>
<html lang="sk">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Raritio – vizitka</title>
<style>
  @page { size: 55mm 85mm; margin: 0; }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body { width: 55mm; height: 85mm; }
  body {
    background: #07080d;
    font-family: 'Segoe UI', system-ui, -apple-system, Roboto, sans-serif;
    -webkit-print-color-adjust: exact;
    print-color-adjust: exact;
  }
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
  .card::before {
    content: '';
    position: absolute;
    inset: 2.2mm;
    border: 0.22mm solid rgba(245, 214, 123, 0.32);
    border-radius: 2.2mm;
    pointer-events: none;
  }
  .card::after {
    content: '';
    position: absolute;
    top: 0;
    left: 0;
    right: 0;
    height: 0.4mm;
    background: linear-gradient(90deg, transparent, rgba(96, 165, 250, 0.9), rgba(167, 139, 250, 0.9), transparent);
  }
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
</style>
</head>
<body>
  <div class="card">
    <img class="icon" src="icon.png" alt="Raritio">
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
    </div>
  </div>
</body>
</html>
"""

html = TEMPLATE.replace('__QR__', qr_svg)
OUT.write_text(html, encoding='utf-8', newline='\n')
print(f'wrote {OUT} ({len(html)} bytes)')
