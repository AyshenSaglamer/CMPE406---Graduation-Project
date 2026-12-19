"""Build the jury demo photo set (Day 7) from a folder of real meal photos.

Copies the chosen photos with numbered names in demo order, and adds a dark and a blurred copy of the first one for
the photo-quality scene. Photos stay outside Git (they are not ours to publish).

    python tools/make_demo_set.py --photos "<Grad foods>" --out "<demo folder>"
"""

import argparse
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter, ImageOps

# (scene, file in --photos, what the jury should see). The backend takes 5 photos per user and day, so the main flow is
# photos 1-5; 6 and 7 are spares for another demo account.
DEMO = [
    ("1_hamburger", "hamburger.jpeg", "high: pre-selected, one tap"),
    ("2_baklava", "baklava1.jpeg", "high: Turkish dessert"),
    ("3_lahmacun", "lahmacun.jpeg", "medium: 3 choices, best pre-selected"),
    ("4_manti_unsure", "mantı.jpeg", "low: patient picks from 3 choices"),
    ("6_yedek_yaprak_sarma", "yaprak sarma.jpeg", "spare, high: two regions, shown one by one"),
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
    ImageEnhance.Brightness(first).enhance(0.1).save(args.out / "5_dark.jpg", quality=90)
    first.filter(ImageFilter.GaussianBlur(radius=6)).save(args.out / "7_yedek_blurry.jpg", quality=90)
    print("5_dark.jpg, 7_yedek_blurry.jpg  (quality warnings)")


if __name__ == "__main__":
    main()
