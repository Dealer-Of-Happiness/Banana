#!/usr/bin/env python3
"""Checks the finished 4.0 screenshot sets and writes what goes with them:
a contact sheet per device (the English pictures side by side) and
shots/MANIFEST.json, which lists every file with its size in pixels and
in bytes.

    finish400.py <out> [contact language]

<out>/shots/<locale>/<device>/NN.png are the pictures of compose400.py.
A picture of the wrong size, with an alpha channel, or missing from a set
is reported and makes the run fail.
"""
import json
import os
import sys

from PIL import Image

OUT = sys.argv[1]
CONTACT = sys.argv[2] if len(sys.argv) > 2 else "en-US"
SHOTS = os.path.join(OUT, "shots")
LOCALES = ["en-US", "de-DE", "fr-FR", "es-ES", "it", "pt-BR", "ru", "uk", "el", "ja", "ko", "zh-Hans", "zh-Hant"]
DEVICES = {"iphone69": ((1320, 2868), 8), "ipad13": ((2064, 2752), 8), "mac": ((2880, 1800), 7)}

problems = []
files = []
for locale in LOCALES:
    for device, (size, count) in DEVICES.items():
        for number in range(1, count + 1):
            relative = os.path.join(locale, device, f"{number:02d}.png")
            path = os.path.join(SHOTS, relative)
            if not os.path.exists(path):
                problems.append(f"missing {relative}")
                continue
            with Image.open(path) as image:
                if image.size != size:
                    problems.append(f"{relative}: {image.size}, wanted {size}")
                if image.mode != "RGB":
                    problems.append(f"{relative}: mode {image.mode}, wanted RGB without alpha")
                if not image.info.get("icc_profile"):
                    problems.append(f"{relative}: no colour profile")
                files.append({
                    "path": relative, "locale": locale, "device": device, "scene": number,
                    "width": image.size[0], "height": image.size[1], "bytes": os.path.getsize(path),
                })

manifest = {
    "app": "AiGoodbye", "version": "4.0.0",
    "sets": {device: {"width": size[0], "height": size[1], "perLocale": count}
             for device, (size, count) in DEVICES.items()},
    "locales": LOCALES,
    "count": len(files),
    "files": files,
}
with open(os.path.join(SHOTS, "MANIFEST.json"), "w", encoding="utf-8") as out:
    json.dump(manifest, out, indent=1)

for device, (size, count) in DEVICES.items():
    height = 1200 if device != "mac" else 700
    pictures = []
    for number in range(1, count + 1):
        path = os.path.join(SHOTS, CONTACT, device, f"{number:02d}.png")
        if os.path.exists(path):
            picture = Image.open(path).convert("RGB")
            pictures.append(picture.resize((round(picture.width * height / picture.height), height), Image.LANCZOS))
    if not pictures:
        continue
    gap = 24
    # The Mac's pictures are wide: two rows.
    rows = [pictures] if device != "mac" else [pictures[:4], pictures[4:]]
    width = max(sum(p.width for p in row) + gap * (len(row) + 1) for row in rows)
    sheet = Image.new("RGB", (width, len(rows) * (height + gap) + gap), (24, 22, 34))
    for index, row in enumerate(rows):
        x = gap
        for picture in row:
            sheet.paste(picture, (x, gap + index * (height + gap)))
            x += picture.width + gap
    name = f"contact-{device}.jpg" if CONTACT == "en-US" else f"contact-{device}-{CONTACT}.jpg"
    sheet.save(os.path.join(OUT, name), "JPEG", quality=88)

print(len(files), "pictures in the manifest")
for problem in problems:
    print("PROBLEM", problem)
sys.exit(1 if problems else 0)
