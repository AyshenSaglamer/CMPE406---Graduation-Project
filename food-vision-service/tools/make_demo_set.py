"""Build the jury demo photo set (Day 7) from a folder of real meal photos.

Copies the chosen photos with numbered names in demo order, and adds a dark and a blurred copy of the first one for
the photo-quality scene. Photos stay outside Git (they are not ours to publish).

    python tools/make_demo_set.py --photos "<Grad foods>" --out "<demo folder>"
"""

import argparse
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter, ImageOps

# (scene, file in --photos, what the jury should see). Only foods in the catalog, recognised with high confidence;
# the low-confidence scene uses a dish the model knows but is unsure about.
DEMO = [
    ("1_hamburger", "hamburger.jpeg", "high: pre-selected, one tap"),
    ("2_baklava", "baklava2.jpeg", "high: Turkish dessert"),
    ("3_yaprak_sarma", "yaprak sarma.jpeg", "high: Turkish dish"),
    ("4_lahmacun", "lahmacun.jpeg", "medium: 3 choices, best pre-selected"),
    ("5_manti_unsure", "mantı.jpeg", "low: patient picks from 3 choices"),
]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--photos", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)

    for scene, name, expected in DEMO:
        image = ImageOps.exif_transpose(Image.open(args.photos / name)).convert("RGB")
        image.thumbnail((1600, 1600))
        image.save(args.out / f"{scene}.jpg", quality=90)
        print(f"{scene}.jpg  <- {name}  ({expected})")

    first = Image.open(args.out / f"{DEMO[0][0]}.jpg")
    ImageEnhance.Brightness(first).enhance(0.1).save(args.out / "6_dark.jpg", quality=90)
    first.filter(ImageFilter.GaussianBlur(radius=6)).save(args.out / "7_blurry.jpg", quality=90)
    print("6_dark.jpg, 7_blurry.jpg  (quality warnings)")


if __name__ == "__main__":
    main()
