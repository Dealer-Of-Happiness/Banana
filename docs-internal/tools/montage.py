import sys, os
from PIL import Image, ImageDraw, ImageFont
# usage: montage.py out.jpg cellwidth file...
out, w = sys.argv[1], int(sys.argv[2]); files = sys.argv[3:]
cells = []
for f in files:
    im = Image.open(f).convert("RGB")
    h = int(im.height * w / im.width)
    cells.append((os.path.basename(f), im.resize((w, h), Image.LANCZOS)))
H = max(c[1].height for c in cells) + 22
sheet = Image.new("RGB", (w * len(cells) + 6 * (len(cells) - 1), H), (255, 0, 255))
d = ImageDraw.Draw(sheet)
try: font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", 13)
except Exception: font = ImageFont.load_default()
x = 0
for name, im in cells:
    d.rectangle([x, 0, x + w, 22], fill=(0, 0, 0))
    d.text((x + 4, 4), name.replace(".png", ""), fill=(255, 255, 0), font=font)
    sheet.paste(im, (x, 22)); x += w + 6
sheet.save(out, quality=82)
