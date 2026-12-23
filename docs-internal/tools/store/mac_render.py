#!/usr/bin/env python3
"""Puts a Mac window together from what the app drew of itself, for the
store pictures of a language whose turn came while the screen was locked
(macshots400.sh with RENDER=1): no picture of the real window can be
taken then.

The app's own picture has the whole window but for what AppKit draws: the
three window buttons, the title with the model under it, and the two
round buttons at the trailing edge. Those are taken from a real picture
of the same window in another language (the buttons, which no language
changes) or drawn in the system font by mac_title (the words, read from
the window itself). A sheet is laid over the dimmed window where the Mac
puts it. The result has the size and the transparent corners of a real
picture, so compose400.py treats both alike.

    mac_render.py <render root> <real root> <locale ...>

<render root>/<locale>/render/NN-window.png, NN-sheet.png and NN.txt are
what macshots400.sh wrote; <real root>/en-US/01.png, 05.png and 07.png
are real pictures (a chat, a sheet, the dark chat). Writes
<render root>/<locale>/NN.png.
"""
import os
import re
import subprocess
import sys
import tempfile

from PIL import Image

import compose400 as base

RENDER, REAL = sys.argv[1], sys.argv[2]
LOCALES = sys.argv[3:]
TOOL = os.environ.get("MAC_TITLE", "/tmp/aig-mac-trial-shots/mac_title")
STRIP = 104                     # the title bar, 52 points
LIGHTS = (24, 24, 180, 82)      # the three window buttons
BUTTONS = (2224, 8, 2432, 98)   # the two round buttons
SHEET_AT = (512, 104)
# Title and model: colour of the words as the Mac draws them, in a light
# and in a dark window.
INK = {"light": ((72, 72, 73), (121, 121, 122)), "dark": ((233, 233, 234), (149, 149, 150))}
TITLE_AT = (208, 12)
SUBTITLE_AT = (208, 48)
# Under a sheet the Mac lays a grey veil over the window. Measured on a
# real picture: every colour keeps 39.4 percent of itself and the rest is
# the grey 171 (white becomes 204, the violet a pale violet).
VEIL = ((171, 171, 171), 0.606)


def words(path):
    """The window's title and subtitle, from the app's own account."""
    text = open(path, encoding="utf-8").read()
    match = re.search(r"mac window '(.*)' subtitle '(.*)' UINSWindow", text)
    return (match.group(1), match.group(2)) if match else ("", "")


def line(text, size, weight, colour):
    if not text:
        return None
    with tempfile.NamedTemporaryFile(suffix=".png") as out:
        subprocess.run([TOOL, text, str(size), weight, ",".join(map(str, colour)), out.name], check=True)
        return Image.open(out.name).convert("RGBA").copy()


def rgba(path):
    image = Image.open(path)
    alpha = image.convert("RGBA").split()[3]
    colour = base.load(path)
    colour.putalpha(alpha)
    return colour


def assemble(folder, number, real):
    window = base.load(os.path.join(folder, f"{number}-window.png")).convert("RGBA")
    sheet_path = os.path.join(folder, f"{number}-sheet.png")
    has_sheet = os.path.exists(sheet_path)
    is_dark = sum(window.getpixel((100, 1000))[:3]) < 300
    look = "dark" if is_dark else "light"
    title, subtitle = words(os.path.join(folder, f"{number}.txt"))

    for box in (LIGHTS, BUTTONS):
        window.paste(real[look].crop(box), box[:2])
    title_ink, subtitle_ink = INK[look]
    for text, size, weight, colour, at in [
        (title, 13, "bold", title_ink, TITLE_AT), (subtitle, 11, "regular", subtitle_ink, SUBTITLE_AT),
    ]:
        drawn = line(text, size, weight, colour)
        if drawn:
            window.alpha_composite(drawn, at)
    template = real["sheet"] if has_sheet else real[look]
    if has_sheet:
        grey, weight = VEIL
        window = Image.blend(window, Image.new("RGBA", window.size, grey + (255,)), weight)
        # The window buttons under a sheet (the close button is greyed
        # out there) as the real picture has them.
        window.paste(template.crop(LIGHTS), LIGHTS[:2])

    result = Image.new("RGBA", template.size, (0, 0, 0, 0))
    result.paste(window, (0, 0))
    if has_sheet:
        result.paste(base.load(sheet_path), SHEET_AT)
    result.putalpha(template.split()[3])
    return result


def main():
    real = {state: rgba(os.path.join(REAL, "en-US", name))
            for state, name in [("light", "01.png"), ("sheet", "05.png"), ("dark", "07.png")]}
    for locale in LOCALES:
        folder = os.path.join(RENDER, locale, "render")
        for number in sorted({name[:2] for name in os.listdir(folder) if name.endswith("-window.png")}):
            assemble(folder, number, real).save(os.path.join(RENDER, locale, f"{number}.png"))
        print("assembled", locale)


if __name__ == "__main__":
    main()
