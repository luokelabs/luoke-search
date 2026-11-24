"""A folder for questions that name a kind of thing, one word ("鸟", "花", "ball"): every picture of that kind should
come back, not one (evals/categories.json).

    python3 -I scripts/testbed/make_few.py .dev/testbed-few          (first: the documents come from there)
    python3 -I scripts/testbed/make_categories.py .dev/testbed-cat   (macOS: sips, swift)

    notes/     the 200 generated documents of testbed-few (none names what the pictures show)
    camera/    all 43 of macOS's sample pictures (/Library/User Pictures), as IMG_5xxx.jpg
    drawings/  6 flat drawings (scripts/testbed/cartoons.swift): 3 birds, a fish, a car, a house, as draw-N.png
Names say nothing of what's in a picture. Everything is generated or ships with macOS; nothing is read from the user's
files. Prints the picture each name stands for, which is what the question set's answers are written from.
"""
import os
import shutil
import subprocess
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else ".dev/testbed-cat"
FEW = os.path.join(os.path.dirname(OUT) or ".", "testbed-few", "img5", "notes")
HERE = os.path.dirname(os.path.abspath(__file__))
PICTURES = "/Library/User Pictures"

if os.path.exists(OUT):
    sys.exit("%s exists" % OUT)
if not os.path.isdir(FEW):
    sys.exit("no %s: run make_few.py first" % FEW)
shutil.copytree(FEW, os.path.join(OUT, "notes"))
os.makedirs(os.path.join(OUT, "camera"))
number = 5101
for group in sorted(os.listdir(PICTURES)):
    for name in sorted(os.listdir(os.path.join(PICTURES, group))):
        if not name.endswith(".heic"):
            continue
        out = "IMG_%d.jpg" % number
        subprocess.run(["sips", "-s", "format", "jpeg", "-Z", "1024", os.path.join(PICTURES, group, name),
                        "--out", os.path.join(OUT, "camera", out)], check=True, stdout=subprocess.DEVNULL)
        print("camera/%s\t%s/%s" % (out, group, name[:-5]))
        number += 1
drawn = os.path.join(OUT, ".drawn")
os.makedirs(drawn)
subprocess.run(["swift", os.path.join(HERE, "cartoons.swift"), drawn], check=True)
os.makedirs(os.path.join(OUT, "drawings"))
for index, name in enumerate(sorted(os.listdir(drawn)), 1):
    shutil.copy(os.path.join(drawn, name), os.path.join(OUT, "drawings", "draw-%d.png" % index))
    print("drawings/draw-%d.png\t%s" % (index, name[:-4]))
shutil.rmtree(drawn)
