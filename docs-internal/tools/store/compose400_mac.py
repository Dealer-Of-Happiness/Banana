"""The Mac part of compose400.py: the window as macOS drew it (a picture
taken with `screencapture -l`, corners and a sheet's overhang transparent)
under a one-line headline, at its own size, so every pixel of the window
is the Mac's."""
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter

import compose400 as base

W, H = base.SIZES["mac"]
TOP = 216          # where the window starts
NOMINAL = 84       # headline size
MARGIN = 150


def window(path):
    """The window in sRGB with its transparency."""
    image = Image.open(path)
    alpha = image.convert("RGBA").split()[3]
    colour = base.load(path)
    colour.putalpha(alpha)
    return colour


def headline_width(locale, lines, size):
    f = base.Face(locale, size)
    return f.getlength(lines[0]) + gap(locale, f) + f.getlength(lines[1])


def gap(locale, face):
    """Between the two halves of the headline. A Chinese or Japanese full
    stop brings most of its own space."""
    space = face.main.getlength(" ")
    return space * (0.5 if locale in ("ja", "zh-Hans", "zh-Hant") else 1.4)


def fitted(locale, lines):
    size = NOMINAL
    while size > 40 and headline_width(locale, lines, size) > W - 2 * MARGIN:
        size -= 2
    return size


def compose(raw_path, out_path, lines, locale, size):
    im = base.canvas(W, H)
    d = ImageDraw.Draw(im)
    pill_w, pill_h, pill_y = 150, 14, 46
    d.rounded_rectangle(((W - pill_w) // 2, pill_y, (W + pill_w) // 2, pill_y + pill_h), radius=pill_h // 2, fill=base.PILL)
    # One line: the promise in white, what it rests on in lavender.
    f = base.Face(locale, size)
    between = gap(locale, f)
    first, second = f.getlength(lines[0]), f.getlength(lines[1])
    x = (W - (first + between + second)) / 2
    y = pill_y + pill_h + (TOP - pill_y - pill_h) // 2 - 4
    f.draw_middle(d, x, y, lines[0], base.WHITE)
    f.draw_middle(d, x + first + between, y, lines[1], base.LAVENDER)

    shot = window(raw_path)
    alpha = shot.split()[3]
    x0 = (W - shot.width) // 2
    # The shadow and the glowing edge follow the window's own outline,
    # a sheet's overhang included.
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 180), (x0, TOP + 26), alpha)
    im = Image.alpha_composite(im, shadow.filter(ImageFilter.GaussianBlur(42)))
    edge = 5
    padded = Image.new("L", (shot.width + 4 * edge, shot.height + 4 * edge), 0)
    padded.paste(alpha, (2 * edge, 2 * edge))
    grown = padded.filter(ImageFilter.MaxFilter(2 * edge + 1))
    ring_mask = ImageChops.subtract(grown, padded).point(lambda v: v * 230 // 255)
    gradient = Image.new("RGB", (2, 1))
    gradient.putpixel((0, 0), (143, 192, 255))
    gradient.putpixel((1, 0), (255, 116, 216))
    ring = gradient.resize(padded.size, Image.BILINEAR).convert("RGBA")
    ring.putalpha(ring_mask)
    origin = (x0 - 2 * edge, TOP - 2 * edge)
    im.alpha_composite(ring.filter(ImageFilter.GaussianBlur(14)), origin)
    im.alpha_composite(ring, origin)
    im.alpha_composite(shot, (x0, TOP))
    base.save(im, out_path)


def run(raw_root, out_root, locales):
    for locale in locales:
        captions = [base.CAPTIONS[locale][key] for key in base.SCENES["mac"]]
        sizes = [fitted(locale, lines) for lines in captions]
        shared = max(min(sizes), NOMINAL * 5 // 6)
        for number, (lines, own) in enumerate(zip(captions, sizes), start=1):
            raw = os.path.join(raw_root, locale, f"{number:02d}.png")
            if not os.path.exists(raw):
                print("missing", raw)
                continue
            compose(raw, os.path.join(out_root, locale, "mac", f"{number:02d}.png"), lines, locale, min(own, shared))
        print("mac", locale, "done, headline", shared, "smallest", min(sizes))
