import sys, glob
from PIL import Image
# usage: rotate.py <glob> [flip]
# Turns portrait-shaped captures of a landscape screen the right way up
# (the device is rotated left, so the picture is turned a quarter left).
# With "flip", turns already-landscape pictures upside down instead.
flip = len(sys.argv) > 2 and sys.argv[2] == "flip"
for f in glob.glob(sys.argv[1]):
    im = Image.open(f)
    if flip:
        im.rotate(180).save(f)
    elif im.height > im.width:
        im.rotate(90, expand=True).save(f)
