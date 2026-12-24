#!/usr/bin/env python3
"""Composes the AiGoodbye 4.0 App Store screenshots in every language.

House style, as the 3.x sets had it: a deep night canvas with the icon's
colours as soft light, a small pill, a two-line headline (white, then
lavender) and the real app screen below it with rounded corners, a thin
glowing edge and a soft shadow. For the Mac, the app's own picture of its
window gets the title bar AppKit draws and sits under a one-line headline.

    compose400.py iphone69 <raw>/iphone <out> [locale ...]
    compose400.py ipad13   <raw>/ipad   <out> [locale ...]
    compose400.py mac      <raw>/mac    <out> [locale ...]

<raw>/<locale>/01.png ... are the pictures shots400.sh and macshots400.sh
take; the result is <out>/<locale>/<device>/01.png ... as PNG without an
alpha channel, in sRGB, at the store's exact sizes. Captions come from
captions400.json beside this script.
"""
import io
import json
import os
import sys

from PIL import Image, ImageCms, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
CAPTIONS = json.load(open(os.path.join(HERE, "captions400.json"), encoding="utf-8"))
LOCALES = ["en-US", "de-DE", "fr-FR", "es-ES", "it", "pt-BR", "ru", "uk", "el", "ja", "ko", "zh-Hans", "zh-Hant"]
SIZES = {"iphone69": (1320, 2868), "ipad13": (2064, 2752), "mac": (2880, 1800)}
# Scene number -> caption, per device.
SCENES = {
    "iphone69": ["hero_iphone", "projects", "memory", "voice", "record", "documents", "macmodels_iphone", "privacy"],
    "ipad13": ["hero_ipad", "projects", "memory", "voice", "record", "documents", "macmodels_ipad", "privacy"],
    "mac": ["hero_mac", "documents", "projects", "memory", "mac_models", "mac_share", "mac_made"],
}
BG_TOP, BG_BOTTOM = (13, 11, 30), (20, 13, 46)
PILL = (194, 97, 255)
WHITE, LAVENDER = (255, 255, 255), (196, 181, 253)
SF = "/System/Library/Fonts/SFNS.ttf"
SRGB = ImageCms.createProfile("sRGB")
SRGB_BYTES = ImageCms.ImageCmsProfile(SRGB).tobytes()


def font(locale, size, weight="Bold"):
    if locale == "ja":
        return ImageFont.truetype("/System/Library/Fonts/ヒラギノ角ゴシック W6.ttc", size)
    if locale == "ko":
        return ImageFont.truetype("/System/Library/Fonts/AppleSDGothicNeo.ttc", size, index=6)
    if locale in ("zh-Hans", "zh-Hant"):
        # W6: as heavy as the bold of the other languages' headlines.
        return ImageFont.truetype("/System/Library/Fonts/Hiragino Sans GB.ttc", size, index=2)
    f = ImageFont.truetype(SF, size)
    f.set_variation_by_name(weight)
    return f


class Face:
    """A headline's type. One font, except in Traditional Chinese: its
    full stop and commas sit in the middle of their square, as Taiwan and
    Hong Kong set them, and the heavy font here has only the mainland's corner
    ones, so those marks come from Heiti TC."""
    CENTRED = "。，、：；！？"

    def __init__(self, locale, size):
        self.main = font(locale, size)
        self.marks = (ImageFont.truetype("/System/Library/Fonts/STHeiti Medium.ttc", size, index=0)
                      if locale == "zh-Hant" else None)

    def runs(self, text):
        if not self.marks:
            yield self.main, text
            return
        run, in_marks = "", False
        for character in text:
            is_mark = character in self.CENTRED
            if run and is_mark != in_marks:
                yield (self.marks if in_marks else self.main), run
                run = ""
            run, in_marks = run + character, is_mark
        if run:
            yield (self.marks if in_marks else self.main), run

    def getlength(self, text):
        return sum(f.getlength(run) for f, run in self.runs(text))

    def draw(self, d, x, baseline, text, fill):
        """From x, on the baseline."""
        for f, run in self.runs(text):
            d.text((x, baseline), run, font=f, fill=fill, anchor="ls")
            x += f.getlength(run)

    def draw_centred(self, d, centre, top, text, fill):
        """Centred on `centre`, the font's ascender line at `top`."""
        self.draw(d, centre - self.getlength(text) / 2, top + self.main.getmetrics()[0], text, fill)

    def draw_middle(self, d, x, middle, text, fill):
        """From x, the line's middle (ascender to descender) at `middle`."""
        ascent, descent = self.main.getmetrics()
        self.draw(d, x, middle + (ascent - descent) / 2, text, fill)


def load(path):
    """A screenshot as sRGB pixels: the Simulator and the Mac write
    Display P3, and read as sRGB the violet would come out duller."""
    image = Image.open(path)
    profile = image.info.get("icc_profile")
    image = image.convert("RGB")
    if profile:
        try:
            source = ImageCms.ImageCmsProfile(io.BytesIO(profile))
            image = ImageCms.profileToProfile(image, source, SRGB, outputMode="RGB")
        except ImageCms.PyCMSError:
            pass
    return image


def save(image, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    image.convert("RGB").save(path, "PNG", optimize=True, icc_profile=SRGB_BYTES)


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
    reach = max(small)
    for c, (fx, fy), fr, a in [((14, 90, 110), (0.05, 0.04), 0.55, 150),
                               ((120, 40, 120), (0.98, 0.98), 0.60, 120),
                               ((80, 45, 190), (0.5, 0.58), 0.45, 90)]:
        light = Image.alpha_composite(light, glow(small, (int(fx * small[0]), int(fy * small[1])),
                                                  int(fr * min(small[0], reach)), c, a))
    return Image.alpha_composite(im, light.resize((W, H), Image.BICUBIC))


def fitted(locale, lines, max_width, start, floor=30):
    size = start
    while size > floor:
        f = Face(locale, size)
        if all(f.getlength(line) <= max_width for line in lines):
            return size
        size -= 2
    return size


def framed(im, screen, x, y, radius, unit):
    """The screen on the canvas: shadow, glowing edge, rounded corners."""
    W, H = im.size
    sw, sh = screen.size
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (x, y + int(24 * unit), x + sw, y + sh + int(24 * unit)), radius=radius, fill=(0, 0, 0, 170))
    im = Image.alpha_composite(im, shadow.filter(ImageFilter.GaussianBlur(int(40 * unit))))
    edge = max(3, int(5 * unit))
    ring = Image.new("RGBA", (sw + 2 * edge, sh + 2 * edge), (0, 0, 0, 0))
    gradient = Image.new("RGB", (2, 1))
    gradient.putpixel((0, 0), (143, 192, 255))
    gradient.putpixel((1, 0), (255, 116, 216))
    gradient = gradient.resize(ring.size, Image.BILINEAR)
    mask = Image.new("L", ring.size, 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle((0, 0, ring.width - 1, ring.height - 1), radius=radius + edge, fill=230)
    md.rounded_rectangle((edge, edge, edge + sw - 1, edge + sh - 1), radius=radius, fill=0)
    ring.paste(gradient, (0, 0), mask)
    im.alpha_composite(ring.filter(ImageFilter.GaussianBlur(int(14 * unit))), (x - edge, y - edge))
    im.alpha_composite(ring, (x - edge, y - edge))
    # Drawn four times the size and scaled down: a smooth corner.
    big = Image.new("L", (sw * 2, sh * 2), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, sw * 2 - 1, sh * 2 - 1), radius=radius * 2, fill=255)
    im.paste(screen, (x, y), big.resize((sw, sh), Image.LANCZOS))
    return im


def compose_touch(raw_path, out_path, lines, locale, device, size):
    W, H = SIZES[device]
    im = canvas(W, H)
    d = ImageDraw.Draw(im)
    unit = W / 1320.0 if device == "iphone69" else W / 2064.0 * 1.25
    margin = int(70 * unit)
    nominal = int(92 * unit)
    pill_w, pill_h = int(120 * unit), int(12 * unit)
    pill_y = int(64 * unit)
    d.rounded_rectangle(((W - pill_w) // 2, pill_y, (W + pill_w) // 2, pill_y + pill_h), radius=pill_h // 2, fill=PILL)
    # The headline's place is the same in every picture of a set: two
    # lines at the nominal size. A longer headline is set smaller and
    # stays centred in that space, so the screens below line up.
    block_top = pill_y + pill_h + int(34 * unit)
    gap = int(nominal * 1.28)
    block_height = gap + nominal
    f = Face(locale, size)
    own_gap = int(size * 1.28)
    y1 = block_top + (block_height - (own_gap + size)) // 2
    f.draw_centred(d, W // 2, y1, lines[0], WHITE)
    f.draw_centred(d, W // 2, y1 + own_gap, lines[1], LAVENDER)
    top = block_top + block_height + int(70 * unit)

    raw = load(raw_path)
    bottom = int(56 * unit)
    scale = min((H - top - bottom) / raw.height, (W - 2 * margin) / raw.width)
    sw, sh = int(raw.width * scale), int(raw.height * scale)
    screen = raw.resize((sw, sh), Image.LANCZOS)
    radius = int(sw * (0.118 if device == "iphone69" else 0.036))
    im = framed(im, screen, (W - sw) // 2, top, radius, unit)
    save(im, out_path)


def touch(device, raw_root, out_root, locales):
    W, _ = SIZES[device]
    unit = W / 1320.0 if device == "iphone69" else W / 2064.0 * 1.25
    width = W - 2 * int(70 * unit)
    for locale in locales:
        captions = [CAPTIONS[locale][key] for key in SCENES[device]]
        sizes = [fitted(locale, lines, width, int(92 * unit)) for lines in captions]
        # One size for the set where the headlines allow it: the size the
        # longest needs, but not below 72 of the nominal 92, so a single
        # long headline does not shrink the other seven.
        shared = max(min(sizes), int(72 * unit))
        for number, (lines, own) in enumerate(zip(captions, sizes), start=1):
            raw = os.path.join(raw_root, locale, f"{number:02d}.png")
            if not os.path.exists(raw):
                print("missing", raw)
                continue
            out = os.path.join(out_root, locale, device, f"{number:02d}.png")
            compose_touch(raw, out, lines, locale, device, min(own, shared))
        print(device, locale, "done, headline", shared, "smallest", min(sizes))


def main():
    device, raw_root, out_root = sys.argv[1:4]
    locales = sys.argv[4:] or LOCALES
    if device == "mac":
        import compose400_mac
        compose400_mac.run(raw_root, out_root, locales)
    else:
        touch(device, raw_root, out_root, locales)


if __name__ == "__main__":
    main()
