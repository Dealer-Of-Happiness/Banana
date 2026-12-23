#!/usr/bin/env python3
"""Draws the floor plan the sample project chat has attached (DemoContent,
AIG_DEMO_PICTURE): a sheet of paper with a three-room flat on it, lying on
a desk, as a photo of a printed plan looks. No words on it, so one picture
serves every language.

    floor_plan.py <output.jpg>
"""
import random
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 1200
random.seed(7)
desk = Image.new("RGB", (S, S), (196, 164, 128))
grain = ImageDraw.Draw(desk)
for _ in range(900):
    y = random.randrange(S)
    shade = random.randint(-14, 10)
    grain.line((0, y, S, y + random.randint(-6, 6)), fill=(196 + shade, 164 + shade, 128 + shade), width=random.randint(1, 3))
desk = desk.filter(ImageFilter.GaussianBlur(1.4))

sheet = Image.new("RGBA", (860, 1010), (252, 251, 247, 255))
d = ImageDraw.Draw(sheet)
INK = (44, 48, 66)
SOFT = (150, 156, 176)
FILL = (233, 229, 250)
x0, y0, x1, y1 = 90, 120, 770, 890
# Rooms, lightly tinted, then the walls over them.
d.rectangle((x0, y0, 430, 520), fill=FILL)
d.rectangle((430, y0, x1, 420), fill=(240, 244, 250))
d.rectangle((x0, 520, 360, y1), fill=(240, 244, 250))
d.rectangle((560, 600, x1, y1), fill=FILL)
W = 12
for a, b in [((x0, y0), (x1, y0)), ((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0)),
             ((430, y0), (430, 520)), ((x0, 520), (300, 520)), ((380, 520), (560, 520)),
             ((430, 420), (640, 420)), ((720, 420), (x1, 420)), ((360, 520), (360, 700)),
             ((360, 790), (360, y1)), ((560, 520), (560, 640)), ((560, 730), (560, y1)), ((560, 600), (x1, 600))]:
    d.line((a, b), fill=INK, width=W)
# Doors: a leaf and its swing.
for (hx, hy, r, start, end) in [(300, 520, 80, 270, 360), (640, 420, 80, 0, 90), (360, 700, 90, 0, 90), (560, 640, 90, 90, 180)]:
    d.arc((hx - r, hy - r, hx + r, hy + r), start, end, fill=SOFT, width=4)
# Windows: a lighter double line in the outer wall.
for (ax, ay, bx, by) in [(170, y0, 340, y0), (520, y0, 690, y0), (x1, 200, x1, 340), (x0, 620, x0, 780), (620, y1, 720, y1)]:
    d.line((ax, ay, bx, by), fill=(252, 251, 247), width=W - 4)
    d.line((ax, ay, bx, by), fill=SOFT, width=3)
# Furniture hints: a bed, a table with chairs, a sofa, the bath.
d.rounded_rectangle((120, 160, 300, 400), radius=10, outline=SOFT, width=4)
d.line((120, 220, 300, 220), fill=SOFT, width=4)
d.ellipse((530, 210, 670, 350), outline=SOFT, width=4)
for cx, cy in [(600, 185), (600, 375), (505, 280), (695, 280)]:
    d.ellipse((cx - 22, cy - 22, cx + 22, cy + 22), outline=SOFT, width=4)
d.rounded_rectangle((120, 780, 330, 860), radius=14, outline=SOFT, width=4)
d.rounded_rectangle((600, 640, 740, 720), radius=30, outline=SOFT, width=4)
d.ellipse((640, 790, 720, 860), outline=SOFT, width=4)
# A scale bar and a north arrow, where a plan has them.
d.line((90, 950, 330, 950), fill=INK, width=4)
for x in (90, 170, 250, 330):
    d.line((x, 940, x, 960), fill=INK, width=4)
d.polygon([(730, 930), (750, 975), (730, 962), (710, 975)], fill=INK)

sheet = sheet.rotate(-4.0, resample=Image.BICUBIC, expand=True)
shadow = Image.new("RGBA", sheet.size, (0, 0, 0, 0))
shadow.paste((40, 28, 16, 110), (0, 0), sheet.split()[3])
shadow = shadow.filter(ImageFilter.GaussianBlur(14))
ox, oy = (S - sheet.width) // 2, (S - sheet.height) // 2
desk.paste(shadow, (ox + 10, oy + 16), shadow)
desk.paste(sheet, (ox, oy), sheet)
# A pencil across the corner, so it reads as a desk and not as a scan.
pencil = Image.new("RGBA", (520, 26), (0, 0, 0, 0))
pd = ImageDraw.Draw(pencil)
pd.rectangle((0, 0, 440, 25), fill=(245, 190, 60))
pd.polygon([(440, 0), (500, 13), (440, 25)], fill=(232, 205, 170))
pd.polygon([(490, 9), (519, 13), (490, 17)], fill=(50, 50, 55))
pd.rectangle((0, 0, 40, 25), fill=(220, 120, 130))
pencil = pencil.rotate(28, resample=Image.BICUBIC, expand=True)
desk.paste(pencil, (640, 880), pencil)
desk.filter(ImageFilter.GaussianBlur(0.6)).save(sys.argv[1], quality=92)
print("wrote", sys.argv[1])
