"""Generate the native launch logo used before the Flutter splash appears."""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT = ROOT / "assets" / "fonts" / "Roboto-Bold.ttf"
RES = ROOT / "android" / "app" / "src" / "main" / "res"
S = 4  # supersampling factor
DESIGN = 240 * S
OUTPUTS = {
    "drawable-mdpi": 160,
    "drawable-hdpi": 240,
    "drawable-xhdpi": 320,
    "drawable-xxhdpi": 480,
    "drawable-xxxhdpi": 640,
}


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def multi_gradient(w, h, stops, alpha=255):
    """Vertical-ish diagonal gradient; stops = [(position, (r,g,b)), ...]."""
    img = Image.new("RGBA", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = (x / max(1, w - 1)) * 0.55 + (y / max(1, h - 1)) * 0.45
            left = stops[0]
            right = stops[-1]
            for i in range(len(stops) - 1):
                if stops[i][0] <= t <= stops[i + 1][0]:
                    left, right = stops[i], stops[i + 1]
                    break
            span = max(0.001, right[0] - left[0])
            color = lerp(left[1], right[1], (t - left[0]) / span)
            px[x, y] = (*color, alpha)
    return img


def rounded_mask(w, h, radius):
    mask = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, w - 1, h - 1), radius=radius, fill=255)
    return mask


def card_image(w, h, radius, stops, alpha=255, border=None, border_width=0):
    grad = multi_gradient(w, h, stops, alpha=alpha)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    img.paste(grad, (0, 0), rounded_mask(w, h, radius))
    if border and border_width:
        draw = ImageDraw.Draw(img)
        draw.rounded_rectangle(
            (0, 0, w - 1, h - 1),
            radius=radius,
            outline=border,
            width=border_width,
        )
    return img


def gradient_text(text, font, stops, w, h):
    mask = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask)
    box = draw.textbbox((0, 0), text, font=font)
    tw, th = box[2] - box[0], box[3] - box[1]
    draw.text(
        ((w - tw) / 2 - box[0], (h - th) / 2 - box[1] - 7 * S),
        text,
        font=font,
        fill=255,
    )
    grad = multi_gradient(w, h, stops).crop((0, 0, w, h))
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.paste(grad, (0, 0), mask)
    return out


def build_master():
    canvas = Image.new("RGBA", (DESIGN, DESIGN), (0, 0, 0, 0))

    side_w, side_h = 86 * S, 120 * S
    side_radius = 13 * S
    left = card_image(
        side_w,
        side_h,
        side_radius,
        [(0.0, (125, 211, 252)), (1.0, (125, 211, 252))],
        alpha=64,
        border=(125, 211, 252, 150),
        border_width=2 * S,
    )
    right = card_image(
        side_w,
        side_h,
        side_radius,
        [(0.0, (192, 132, 252)), (1.0, (240, 171, 252))],
        alpha=58,
        border=(240, 171, 252, 145),
        border_width=2 * S,
    )
    left = left.rotate(-13, resample=Image.BICUBIC, expand=True)
    right = right.rotate(13, resample=Image.BICUBIC, expand=True)

    canvas.alpha_composite(left, (44 * S, 38 * S))
    canvas.alpha_composite(right, (109 * S, 38 * S))

    cw, ch = 92 * S, 130 * S
    center = card_image(
        cw,
        ch,
        15 * S,
        [(0.0, (125, 211, 252)), (0.5, (192, 132, 252)), (1.0, (240, 171, 252))],
        alpha=255,
    )
    inner = card_image(
        cw - 5 * S,
        ch - 5 * S,
        12 * S,
        [(0.0, (13, 25, 43)), (1.0, (16, 26, 43))],
        alpha=255,
        border=(255, 255, 255, 36),
        border_width=1 * S,
    )
    center.alpha_composite(inner, (2 * S, 2 * S))
    # Thin inner inset frame.
    frame = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    fd = ImageDraw.Draw(frame)
    fd.rounded_rectangle(
        (8 * S, 8 * S, cw - 8 * S, ch - 8 * S),
        radius=8 * S,
        outline=(255, 255, 255, 36),
        width=1 * S,
    )
    center.alpha_composite(frame)

    font = ImageFont.truetype(str(FONT), 72 * S)
    center.alpha_composite(
        gradient_text(
            "R",
            font,
            [
                (0.0, (240, 250, 255)),
                (0.38, (125, 211, 252)),
                (0.72, (192, 132, 252)),
                (1.0, (240, 171, 252)),
            ],
            cw,
            ch,
        )
    )
    # Gradient underline beneath the monogram.
    line = multi_gradient(
        46 * S,
        3 * S,
        [(0.0, (125, 211, 252)), (1.0, (240, 171, 252))],
    )
    line_mask = Image.new("L", line.size, 0)
    ImageDraw.Draw(line_mask).rounded_rectangle(
        (0, 0, line.size[0] - 1, line.size[1] - 1), radius=2 * S, fill=255
    )
    center.paste(line, ((cw - line.size[0]) // 2, int(ch * 0.66)), line_mask)

    canvas.alpha_composite(center, (74 * S, 45 * S))
    return canvas


def main():
    master = build_master()
    for folder, size in OUTPUTS.items():
        target = RES / folder
        target.mkdir(parents=True, exist_ok=True)
        image = master.resize((size, size), Image.LANCZOS)
        image.save(target / "launch_logo.png")
        print(f"wrote {target / 'launch_logo.png'} ({size}px)")


if __name__ == "__main__":
    main()
