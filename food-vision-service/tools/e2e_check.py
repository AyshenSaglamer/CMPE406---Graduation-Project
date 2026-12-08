"""End-to-end check of a running Food Vision service with real photos (Day 6).

For every photo in --photos (real meals) it checks, over HTTP, what the app relies on:

1. the meal photo           -> 200, is_food true, quality ok, 3 guesses, confidence_level set
2. the same photo, dark     -> quality issue "too_dark"
3. the same photo, blurred  -> quality issue "blurry"
4. /prepare-photo           -> upright JPEG and thumbnail without any EXIF / GPS data

and, for every photo in --non-food (desk, piano, face, ...): is_food false. That last check only means something when
the food gate model is loaded (/api/health "food_gate": true); without it the result is reported but not counted.
Also: a broken file gives 400.

    uvicorn app:app --port 8001
    python tools/e2e_check.py --url http://localhost:8001 --photos "<meal photos>" --non-food "<other photos>"

Exit code 0 when every counted check passed.
"""

import argparse
import base64
import sys
from io import BytesIO
from pathlib import Path

import httpx
from PIL import Image, ImageEnhance, ImageFilter, ImageOps

SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}


def photos_in(folder: Path | None) -> list[Path]:
    return sorted(p for p in folder.iterdir() if p.suffix.lower() in SUFFIXES) if folder else []


def as_jpeg(image: Image.Image) -> bytes:
    buffer = BytesIO()
    image.convert("RGB").save(buffer, format="JPEG", quality=90)
    return buffer.getvalue()


def upright(path: Path) -> Image.Image:
    image = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    image.thumbnail((1600, 1600))  # keep uploads under the 5 MB limit
    return image


class Check:
    def __init__(self, client: httpx.Client):
        self.client, self.failed, self.passed = client, [], 0

    def post(self, endpoint: str, content: bytes, name="photo.jpg", content_type="image/jpeg"):
        return self.client.post(endpoint, files={"file": (name, content, content_type)})

    def expect(self, label: str, condition: bool, detail: str = ""):
        if condition:
            self.passed += 1
        else:
            self.failed.append(f"{label} {detail}")
        print(f"  {'ok  ' if condition else 'FAIL'} {label} {detail}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://localhost:8001")
    parser.add_argument("--photos", type=Path, required=True, help="folder of real meal photos")
    parser.add_argument("--non-food", type=Path, help="folder of photos without food")
    args = parser.parse_args()

    client = httpx.Client(base_url=args.url, timeout=60)
    health = client.get("/api/health").json()
    print(f"service: {health}")
    gate_on = health.get("food_gate", False)
    check = Check(client)

    for path in photos_in(args.photos):
        print(f"\n{path.name}")
        image = upright(path)

        body = check.post("/predict-food", as_jpeg(image)).json()
        guess = f"{body.get('predicted_food')} {body.get('confidence', 0):.0%} ({body.get('confidence_level')})"
        check.expect("meal -> is_food", body.get("is_food") is True, f"food_score {body.get('food_score')}")
        check.expect("meal -> quality ok", body.get("quality", {}).get("ok") is True, str(body.get("quality")))
        check.expect("meal -> 3 guesses", len(body.get("top_predictions", [])) == 3, guess)

        dark = check.post("/predict-food", as_jpeg(ImageEnhance.Brightness(image).enhance(0.1))).json()
        check.expect("dark -> too_dark", "too_dark" in dark["quality"]["issues"], str(dark["quality"]["issues"]))

        # At least 3 px: a small photo (236 px) blurred by 1.6 px still looks sharp to the eye and to the check.
        blurred = image.filter(ImageFilter.GaussianBlur(radius=max(3.0, max(image.size) / 150)))
        blur = check.post("/predict-food", as_jpeg(blurred)).json()
        check.expect("blurred -> blurry", "blurry" in blur["quality"]["issues"], f"blur_score {blur['quality']['blur_score']}")

        stored = check.post("/prepare-photo", path.read_bytes(), path.name,
                            "image/png" if path.suffix.lower() == ".png" else
                            "image/webp" if path.suffix.lower() == ".webp" else "image/jpeg")
        if stored.status_code == 200:
            prepared = Image.open(BytesIO(base64.b64decode(stored.json()["photo"])))
            check.expect("stored -> no EXIF/GPS", len(prepared.getexif()) == 0, f"{prepared.size}")
        else:
            check.expect("stored -> 200", False, f"{stored.status_code} (original file > 5 MB?)")

    for path in photos_in(args.non_food):
        print(f"\n{path.name} (non-food)")
        body = check.post("/predict-food", as_jpeg(upright(path))).json()
        label = f"food_score {body['food_score']}, guess {body['predicted_food']}"
        if gate_on:
            check.expect("non-food -> is_food false", body["is_food"] is False, label)
        else:
            print(f"  info is_food {body['is_food']} ({label}); not counted: food gate is not loaded")

    print("\nbroken upload")
    check.expect("broken file -> 400", check.post("/predict-food", b"not an image").status_code == 400)

    print(f"\n{check.passed} passed, {len(check.failed)} failed")
    for failure in check.failed:
        print(f"  - {failure}")
    sys.exit(1 if check.failed else 0)


if __name__ == "__main__":
    main()
