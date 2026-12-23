#!/usr/bin/env python3
"""The website's pictures from the English store set: docs/shot-1.jpg to
shot-5.jpg (600 x 1298, the size the page asks for) and docs/og-image.png
(1200 x 630, the picture a shared link shows).

    site_images.py <store shots folder> <repo>/docs

<store shots folder> is the one with en-US/iphone69/01.png in it.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

import compose400 as base

SHOTS, DOCS = sys.argv[1], sys.argv[2]
# Which of the eight iPhone pictures the page shows, in its order: the
# chat, a project, memory, documents, and the model list with a Mac's.
CHOSEN = [1, 2, 3, 6, 7]

for position, number in enumerate(CHOSEN, start=1):
    shot = Image.open(os.path.join(SHOTS, "en-US", "iphone69", f"{number:02d}.png")).convert("RGB")
    height = round(shot.height * 600 / shot.width)
    small = shot.resize((600, height), Image.LANCZOS)
    top = (height - 1298) // 2
    small.crop((0, top, 600, top + 1298)).save(
        os.path.join(DOCS, f"shot-{position}.jpg"), "JPEG", quality=88, optimize=True, progressive=True)

W, H = 1200, 630
im = base.canvas(W, H)
d = ImageDraw.Draw(im)
icon = Image.open(os.path.join(DOCS, "icon.png")).convert("RGBA").resize((236, 236), Image.LANCZOS)
mask = Image.new("L", (236 * 4, 236 * 4), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, 236 * 4 - 1, 236 * 4 - 1), radius=53 * 4, fill=255)
mask = mask.resize((236, 236), Image.LANCZOS)
x, y = 96, (H - 236) // 2
glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(glow).rounded_rectangle((x - 6, y - 6, x + 242, y + 242), radius=58, fill=(150, 96, 255, 150))
im = Image.alpha_composite(im, glow.filter(ImageFilter.GaussianBlur(28)))
im.paste(icon, (x, y), mask)
d = ImageDraw.Draw(im)
left = 400
d.text((left, 196), "AiGoodbye", font=base.font("en-US", 96), fill=base.WHITE)
regular = base.font("en-US", 40, weight="Regular")
d.text((left, 318), "Private AI that runs entirely", font=regular, fill=(226, 222, 244))
d.text((left, 368), "on your iPhone, iPad and Mac.", font=regular, fill=(226, 222, 244))
d.text((left, 452), "Free  ·  Offline  ·  Data Not Collected", font=base.font("en-US", 33, weight="Semibold"), fill=base.LAVENDER)
im.convert("RGB").save(os.path.join(DOCS, "og-image.png"), "PNG", optimize=True)
print("wrote shot-1.jpg to shot-5.jpg and og-image.png in", DOCS)
