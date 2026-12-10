#!/usr/bin/env python3
"""Compose AiGoodbye App Store screenshots in every language.

House style: deep night canvas with the icon's colours as soft light, a
purple pill, a two-line headline (white, then lavender) and the real app
screen below with rounded corners, a thin neon edge and a soft shadow.

usage: compose_store.py <raw_root> <captions_dir> <out_root> <device> <lang...>
  raw_root/<lang>/<lang>-01-hero.png ... (from AIGoodbyeStoreShots)
  captions_dir/<lang>.json (key "captions"); en from source-en.json
  device: phone (1320x2868) or ipad (2064x2752)
"""
import json, os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SHOTS = [("01-hero", "hero"), ("02-voice", "voice"), ("03-recording", "record"),
         ("04-document", "document"), ("05-language", "language"), ("06-models", "models")]
SIZES = {"phone": (1320, 2868), "ipad": (2064, 2752)}
BG_TOP, BG_BOTTOM = (13, 11, 30), (20, 13, 46)
PILL = (194, 97, 255)
WHITE, LAVENDER = (255, 255, 255), (196, 181, 253)
SF = "/System/Library/Fonts/SFNS.ttf"


def font(lang, size):
    if lang == "ja":
        return ImageFont.truetype("/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc", size)
    if lang == "ko":
        return ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", size, index=6)
    if lang in ("zh-Hans", "zh-Hant"):
        return ImageFont.truetype("/System/Library/Fonts/STHeiti Medium.ttc", size,
                                  index=1 if lang == "zh-Hans" else 0)
    f = ImageFont.truetype(SF, size)
    f.set_variation_by_name("Bold")
    return f


def glow(size, center, radius, color, alpha):
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x, y = center
    d.ellipse((x - radius, y - radius, x + radius, y + radius), fill=color + (alpha,))
    return layer.filter(ImageFilter.GaussianBlur(radius * 0.55))


def canvas(W, H):
    base = Image.new("RGB", (1, H))
    px = base.load()
    for y in range(H):
        t = y / (H - 1)
        px[0, y] = tuple(int(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3))
    im = base.resize((W, H)).convert("RGBA")
    # The icon's colours as light: teal top left, magenta bottom right,
    # violet behind the screen. Blurred small, scaled up: smooth and fast.
    small = (W // 8, H // 8)
    light = Image.new("RGBA", small, (0, 0, 0, 0))
    for c, (fx, fy), fr, a in [((14, 90, 110), (0.05, 0.04), 0.55, 150),
                               ((120, 40, 120), (0.98, 0.98), 0.60, 120),
                               ((80, 45, 190), (0.5, 0.58), 0.45, 90)]:
        light = Image.alpha_composite(light, glow(small, (int(fx * small[0]), int(fy * small[1])),
                                                  int(fr * small[0]), c, a))
    im = Image.alpha_composite(im, light.resize((W, H), Image.BICUBIC))
    return im


def fit_font(lang, lines, max_w, start):
    size = start
    while size > 30:
        f = font(lang, size)
        if all(f.getlength(l) <= max_w for l in lines):
            return f, size
        size -= 2
    return font(lang, size), size


def compose(raw_path, out_path, lines, lang, W, H):
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    unit = W / 1320.0 if W < H * 0.6 else W / 2064.0 * 1.25
    margin = int(70 * unit)
    f, fsize = fit_font(lang, lines, W - 2 * margin, int(92 * unit))
    pill_w, pill_h = int(120 * unit), int(12 * unit)
    pill_y = int(64 * unit)
    d.rounded_rectangle(((W - pill_w) // 2, pill_y, (W + pill_w) // 2, pill_y + pill_h), radius=pill_h // 2, fill=PILL)
    y1 = pill_y + pill_h + int(34 * unit)
    gap = int(fsize * 1.28)
    d.text((W // 2, y1), lines[0], font=f, fill=WHITE, anchor="ma")
    d.text((W // 2, y1 + gap), lines[1], font=f, fill=LAVENDER, anchor="ma")
    top = y1 + gap + fsize + int(70 * unit)

    raw = Image.open(raw_path).convert("RGB")
    bottom = int(56 * unit)
    scale = min((H - top - bottom) / raw.height, (W - 2 * margin) / raw.width)
    sw, sh = int(raw.width * scale), int(raw.height * scale)
    screen = raw.resize((sw, sh), Image.LANCZOS)
    x = (W - sw) // 2
    y = top
    radius = int(sw * (0.115 if H > W * 1.6 else 0.045))
    # Shadow.
    sh_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh_layer).rounded_rectangle((x, y + int(24 * unit), x + sw, y + sh + int(24 * unit)),
                                               radius=radius, fill=(0, 0, 0, 170))
    im = Image.alpha_composite(im, sh_layer.filter(ImageFilter.GaussianBlur(int(40 * unit))))
    # Neon edge: a gradient ring just outside the screen.
    edge = int(5 * unit)
    ring = Image.new("RGBA", (sw + 2 * edge, sh + 2 * edge), (0, 0, 0, 0))
    grad = Image.new("RGB", (2, 1))
    grad.putpixel((0, 0), (143, 192, 255))
    grad.putpixel((1, 0), (255, 116, 216))
    grad = grad.resize((sw + 2 * edge, sh + 2 * edge), Image.BILINEAR)
    mask = Image.new("L", ring.size, 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle((0, 0, ring.width - 1, ring.height - 1), radius=radius + edge, fill=230)
    md.rounded_rectangle((edge, edge, edge + sw - 1, edge + sh - 1), radius=radius, fill=0)
    ring.paste(grad, (0, 0), mask)
    glow_ring = ring.filter(ImageFilter.GaussianBlur(int(14 * unit)))
    im.alpha_composite(glow_ring, (x - edge, y - edge))
    im.alpha_composite(ring, (x - edge, y - edge))
    # The screen itself.
    smask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(smask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius=radius, fill=255)
    im.paste(screen, (x, y), smask)
    im.convert("RGB").save(out_path, "PNG", optimize=True)


def main():
    raw_root, cap_dir, out_root, device = sys.argv[1:5]
    langs = sys.argv[5:]
    W, H = SIZES[device]
    for lang in langs:
        src = os.path.join(cap_dir, "source-en.json" if lang == "en" else f"{lang}.json")
        caps = json.load(open(src))["captions"]
        os.makedirs(os.path.join(out_root, lang), exist_ok=True)
        for shot, key in SHOTS:
            raw = os.path.join(raw_root, lang, f"{lang}-{shot}.png")
            if not os.path.exists(raw):
                print("missing", raw)
                continue
            if key == "hero" and device == "ipad":
                key = "hero_ipad"
            out = os.path.join(out_root, lang, f"{shot}.png")
            compose(raw, out, caps[key], lang, W, H)
        print(lang, "done")


if __name__ == "__main__":
    main()
