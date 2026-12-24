"""Tests for the Food Vision API. They do not need the real 95 MB weights: a tiny fake model stands in for ResNet50.

Run from food-vision-service/:  python -m pytest -q
"""

import math
from io import BytesIO

import pytest
import torch
import torch.nn as nn
from fastapi.testclient import TestClient
from PIL import Image

import app as food_app

CLASSES = ["pizza", "hamburger", "lahmacun", "sushi"]


class FakeModel(nn.Module):
    """Always answers hamburger > pizza > lahmacun > sushi, whatever the photo."""

    def forward(self, x):
        logits = torch.tensor([[1.0, 3.0, 0.5, -1.0]])
        return logits.repeat(x.shape[0], 1)


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setattr(food_app, "food_classes", CLASSES)
    monkeypatch.setattr(food_app, "food_model", FakeModel())
    monkeypatch.setattr(food_app, "detector", None)
    monkeypatch.setattr(food_app, "food_gate", None)  # fallback rule unless a test installs a FakeGate
    # Not used as a context manager, so the lifespan (which loads the real weights) does not run.
    return TestClient(food_app.app)


def image_bytes(fmt="JPEG", size=(64, 64)) -> bytes:
    buffer = BytesIO()
    Image.new("RGB", size, (200, 120, 40)).save(buffer, format=fmt)
    return buffer.getvalue()


def post(client, content: bytes, content_type="image/jpeg", name="meal.jpg"):
    return client.post("/predict-food", files={"file": (name, content, content_type)})


@pytest.mark.parametrize("fmt,content_type", [("JPEG", "image/jpeg"), ("PNG", "image/png"), ("WEBP", "image/webp")])
def test_predicts_top3_in_backend_format(client, fmt, content_type):
    response = post(client, image_bytes(fmt), content_type)

    assert response.status_code == 200
    body = response.json()
    # FastApiFoodResult in the backend reads exactly these fields.
    assert body["success"] is True
    assert body["model"] == "ResNet50"
    assert body["predicted_food"] == "hamburger"
    assert [p["food"] for p in body["top_predictions"]] == ["hamburger", "pizza", "lahmacun"]
    assert body["confidence"] == body["top_predictions"][0]["confidence"]
    assert all(0 <= p["confidence"] <= 1 for p in body["top_predictions"])
    assert body["requires_user_confirmation"] is True
    # No detector: one dish for the whole photo.
    assert body["items"] == []
    assert body["multiple_foods"] is False


def test_rejects_wrong_content_type(client):
    assert post(client, image_bytes(), "application/pdf", "meal.pdf").status_code == 400


def test_rejects_empty_file(client):
    assert post(client, b"").status_code == 400


def test_rejects_corrupted_image(client):
    assert post(client, image_bytes()[:100]).status_code == 400


def test_rejects_file_pretending_to_be_image(client):
    # The declared type and the name say JPEG, the bytes do not: the bytes decide.
    assert post(client, b"%PDF-1.4\n%fake meal photo\n", "image/jpeg", "meal.jpg").status_code == 400
    # A real image, but GIF is not allowed: caught by the format check after Pillow opens it.
    buffer = BytesIO()
    Image.new("RGB", (16, 16)).save(buffer, format="GIF")
    assert post(client, buffer.getvalue(), "image/jpeg", "meal.jpg").status_code == 400


def test_rejects_file_over_5_mb(client):
    too_big = image_bytes() + b"\0" * (5 * 1024 * 1024)
    assert post(client, too_big).status_code == 413


def test_rejects_decompression_bomb(client):
    # A small PNG file that claims ~64 MP: must be refused before it is decoded.
    assert post(client, image_bytes("PNG", (8000, 8000)), "image/png").status_code == 400


def test_does_not_write_photos_to_disk(client, tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    post(client, image_bytes())
    assert list(tmp_path.iterdir()) == []


def test_upload_image_endpoint_is_gone(client):
    assert post(client, image_bytes()).status_code == 200
    assert client.post("/upload-image", files={"file": ("a.jpg", image_bytes(), "image/jpeg")}).status_code == 404


def test_health_and_predict_answer_503_without_model(monkeypatch):
    monkeypatch.setattr(food_app, "food_model", None)
    client = TestClient(food_app.app)
    assert client.get("/api/health").status_code == 503
    assert post(client, image_bytes()).status_code == 503


def test_health_when_model_loaded(client):
    response = client.get("/api/health")
    assert response.status_code == 200
    assert response.json()["classes"] == len(CLASSES)
    assert response.json()["multi_food"] is False


# --- several foods on one plate -------------------------------------------------------------------------------------

class FakeBox:
    def __init__(self, cls, conf, xyxy):
        self.cls = torch.tensor([cls])
        self.conf = torch.tensor([conf])
        self.xyxy = torch.tensor([xyxy])


class FakeDetector:
    """Mimics ultralytics YOLO.predict for a 200 x 100 photo with two bowls, a table and a tiny orange."""

    names = {45: "bowl", 49: "orange", 60: "dining table"}

    def __init__(self, boxes):
        self.boxes = boxes

    def predict(self, image, verbose=False, conf=0.25):
        class Result:
            pass

        result = Result()
        result.names = self.names
        result.boxes = self.boxes
        return [result]


TWO_BOWLS = [
    FakeBox(45, 0.9, [0, 0, 100, 100]),
    FakeBox(45, 0.8, [100, 0, 200, 100]),
    FakeBox(60, 0.9, [0, 0, 200, 100]),   # the table: not a food region
    FakeBox(49, 0.9, [10, 10, 14, 14]),   # too small
]


def test_finds_each_food_on_a_plate(client, monkeypatch):
    monkeypatch.setattr(food_app, "detector", FakeDetector(TWO_BOWLS))

    body = post(client, image_bytes(size=(200, 100))).json()

    assert body["multiple_foods"] is True
    assert len(body["items"]) == 2
    first, second = body["items"]
    assert first["detector_label"] == "bowl"
    assert first["box"] == [0.0, 0.0, 0.5, 1.0]  # normalised to the photo size
    assert second["box"] == [0.5, 0.0, 1.0, 1.0]
    assert [p["food"] for p in first["top_predictions"]] == ["hamburger", "pizza", "lahmacun"]
    # The whole-photo answer is still there for one-dish plates and older clients.
    assert body["predicted_food"] == "hamburger"


def test_detector_failure_keeps_whole_photo_answer(client, monkeypatch):
    class Broken:
        def predict(self, *args, **kwargs):
            raise RuntimeError("boom")

    monkeypatch.setattr(food_app, "detector", Broken())

    response = post(client, image_bytes())

    assert response.status_code == 200
    assert response.json()["items"] == []


def region(label, conf, box):
    return {"label": label, "confidence": conf, "box": box}


def test_select_regions_drops_duplicates_and_weak_ones():
    kept = food_app.select_regions([
        region("bowl", 0.9, [0, 0, 100, 100]),
        region("bowl", 0.7, [5, 5, 100, 100]),      # same bowl again (IoU > 0.5)
        region("pizza", 0.2, [100, 0, 200, 100]),   # not confident
        region("cup", 0.9, [100, 0, 200, 100]),     # drinks are not food regions
        region("cake", 0.6, [100, 0, 200, 100]),
    ], 200, 100)

    assert [(r["label"], r["confidence"]) for r in kept] == [("bowl", 0.9), ("cake", 0.6)]


def test_select_regions_keeps_at_most_five():
    many = [region("donut", 0.9 - i / 100, [i * 20, 0, i * 20 + 20, 100]) for i in range(8)]
    assert len(food_app.select_regions(many, 160, 100)) == food_app.MAX_ITEMS


def test_crop_adds_padding_inside_the_photo():
    image = Image.new("RGB", (200, 100))
    assert food_app.crop(image, [0, 0, 100, 50]).size == (108, 54)


# ---- Contract 1.1: is_food, food_score, quality, model_version (CONTRACT.md) ------------------------------------


def plate_bytes(brightness=1.0, blur=0, size=(400, 300)) -> bytes:
    """A photo with sharp edges (coloured dots on a light plate), optionally darker/brighter or blurred."""
    import random

    from PIL import ImageDraw, ImageEnhance, ImageFilter

    rng = random.Random(7)
    img = Image.new("RGB", size, (225, 220, 210))
    draw = ImageDraw.Draw(img)
    for _ in range(150):
        x, y, r = rng.randrange(size[0]), rng.randrange(size[1]), rng.randint(3, 18)
        draw.ellipse((x, y, x + r, y + r), fill=(rng.randint(60, 220), rng.randint(40, 180), rng.randint(20, 120)))
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    if brightness != 1.0:
        img = ImageEnhance.Brightness(img).enhance(brightness)
    buffer = BytesIO()
    img.save(buffer, format="JPEG", quality=92)
    return buffer.getvalue()


def test_contract_fields(client, monkeypatch):
    monkeypatch.setattr(food_app, "model_version", "resnet50-3bc8900d")
    body = post(client, plate_bytes()).json()

    assert body["contract_version"] == food_app.CONTRACT_VERSION
    assert body["model_version"] == "resnet50-3bc8900d"
    assert body["is_food"] is True
    assert body["food_score"] == body["top_predictions"][0]["confidence"]
    assert body["quality"] == {
        "ok": True, "issues": [], "brightness": body["quality"]["brightness"], "blur_score": body["quality"]["blur_score"],
    }
    assert 0 <= body["quality"]["brightness"] <= 1 and body["quality"]["blur_score"] > 0


@pytest.mark.parametrize(
    "photo,issue",
    [
        (lambda: plate_bytes(brightness=0.1), "too_dark"),
        (lambda: plate_bytes(brightness=1.8), "too_bright"),
        (lambda: plate_bytes(blur=6), "blurry"),
        (lambda: image_bytes(size=(200, 200)), "blurry"),  # one flat colour: nothing to recognise
    ],
    ids=["dark", "bright", "blurred", "flat"],
)
def test_poor_photos_are_flagged_but_still_answered(client, photo, issue):
    response = post(client, photo())

    assert response.status_code == 200  # not an error: the app asks for a retake
    quality = response.json()["quality"]
    assert quality["ok"] is False
    assert issue in quality["issues"]
    assert set(quality["issues"]) <= {"too_dark", "too_bright", "blurry"}


class UnsureModel(nn.Module):
    """Equal scores for every class: the classifier recognises nothing (like a photo of a piano)."""

    def forward(self, x):
        return torch.zeros(x.shape[0], len(CLASSES))


def test_unsure_photo_without_food_regions_is_not_food(client, monkeypatch):
    monkeypatch.setattr(food_app, "food_model", UnsureModel())
    body = post(client, plate_bytes()).json()

    assert body["is_food"] is False
    assert body["food_score"] == pytest.approx(1 / len(CLASSES), abs=1e-3)
    assert body["top_predictions"]  # the guesses are still there for the app


def test_food_region_makes_photo_food_even_when_classifier_is_unsure(client, monkeypatch):
    monkeypatch.setattr(food_app, "food_model", UnsureModel())
    monkeypatch.setattr(food_app, "detect_regions", lambda image: [{"label": "bowl", "confidence": 0.9,
                                                                    "box": [0, 0, image.width / 2, image.height]}])
    assert post(client, plate_bytes()).json()["is_food"] is True


@pytest.mark.parametrize("confidence, is_food", [(0.45, False), (0.55, True)])
def test_without_food_region_the_guess_must_be_at_least_half_sure(client, monkeypatch, confidence, is_food):
    class Model(nn.Module):
        def forward(self, x):
            logits = torch.zeros(x.shape[0], len(CLASSES))
            logits[:, 0] = math.log(confidence * (len(CLASSES) - 1) / (1 - confidence))
            return logits

    monkeypatch.setattr(food_app, "food_model", Model())
    monkeypatch.setattr(food_app, "detect_regions", lambda image: [])
    body = post(client, plate_bytes()).json()
    assert body["food_score"] == pytest.approx(confidence, abs=1e-3)
    assert body["is_food"] is is_food


def test_weights_version_names_the_file_by_content(tmp_path):
    a, b = tmp_path / "a.pth", tmp_path / "b.pth"
    a.write_bytes(b"weights v1")
    b.write_bytes(b"weights v2")
    assert food_app.weights_version(a).startswith("resnet50-") and len(food_app.weights_version(a)) == 17
    assert food_app.weights_version(a) != food_app.weights_version(b)


def test_health_reports_versions(client, monkeypatch):
    monkeypatch.setattr(food_app, "model_version", "resnet50-3bc8900d")
    body = client.get("/api/health").json()
    assert body["model_version"] == "resnet50-3bc8900d" and body["contract_version"] == food_app.CONTRACT_VERSION


class FakeGate(nn.Module):
    """Food / non-food gate that always gives the same P(food)."""

    def __init__(self, p_food):
        super().__init__()
        self.logit = torch.logit(torch.tensor([[p_food]]))

    def forward(self, x):
        return self.logit.repeat(x.shape[0], 1)


def test_gate_decides_when_loaded_even_if_classifier_is_sure(client, monkeypatch):
    # FakeModel is sure it is a hamburger; the gate says this is not food (a piano): the gate wins.
    monkeypatch.setattr(food_app, "food_gate", FakeGate(0.02))
    body = post(client, plate_bytes()).json()
    assert body["is_food"] is False
    assert body["food_score"] == pytest.approx(0.02, abs=1e-3)


def test_gate_accepts_food_the_classifier_is_unsure_about(client, monkeypatch):
    # A dish outside the 125 classes (mercimek): the classifier is unsure, the gate still sees food.
    monkeypatch.setattr(food_app, "food_model", UnsureModel())
    monkeypatch.setattr(food_app, "food_gate", FakeGate(0.97))
    body = post(client, plate_bytes()).json()
    assert body["is_food"] is True
    assert body["food_score"] == pytest.approx(0.97, abs=1e-3)


def test_food_region_keeps_a_dark_meal_the_gate_rejects():
    region = {"label": "sandwich", "confidence": 0.8, "box": [0, 0, 100, 100]}
    assert food_app.decide_is_food(0.03, [region]) is True
    assert food_app.decide_is_food(0.03, []) is False
    assert food_app.decide_is_food(food_app.GATE_THRESHOLD, []) is True


def test_gate_architecture_matches_saved_weights(tmp_path, monkeypatch):
    path = tmp_path / "gate.pth"
    torch.save(food_app.build_gate().state_dict(), path)
    monkeypatch.setattr(food_app, "GATE_FILE", path)
    assert food_app.load_gate() is not None


def test_missing_or_broken_gate_falls_back_to_rule(tmp_path, monkeypatch):
    monkeypatch.setattr(food_app, "GATE_FILE", tmp_path / "missing.pth")
    assert food_app.load_gate() is None
    broken = tmp_path / "broken.pth"
    broken.write_bytes(b"not a model")
    monkeypatch.setattr(food_app, "GATE_FILE", broken)
    assert food_app.load_gate() is None


def test_health_reports_gate(client, monkeypatch):
    assert client.get("/api/health").json()["food_gate"] is False
    monkeypatch.setattr(food_app, "food_gate", FakeGate(0.9))
    assert client.get("/api/health").json()["food_gate"] is True


# --- Day 3: stored photos (EXIF / GPS removal, thumbnail) and confidence level ---------------------------------------

def phone_photo_bytes() -> bytes:
    """A 400 x 300 JPEG saved sideways like a phone does (Orientation 6 = turn 90 degrees), with GPS and camera data."""
    exif = Image.Exif()
    exif[0x0112] = 6                      # Orientation
    exif[0x010F] = "PhoneMaker"           # camera make
    exif[0x8825] = {1: "N", 2: (41.0, 2.0, 30.0), 3: "E", 4: (29.0, 1.0, 10.0)}  # GPS: a home address
    buffer = BytesIO()
    Image.open(BytesIO(plate_bytes())).save(buffer, format="JPEG", exif=exif)
    return buffer.getvalue()


def decode(b64: str) -> Image.Image:
    import base64
    return Image.open(BytesIO(base64.b64decode(b64)))


def test_phone_photo_test_data_really_has_gps():
    exif = Image.open(BytesIO(phone_photo_bytes())).getexif()
    assert exif[0x0112] == 6 and 0x8825 in exif


def test_prepared_photo_has_no_metadata_and_is_upright(client):
    response = client.post("/prepare-photo", files={"file": ("meal.jpg", phone_photo_bytes(), "image/jpeg")})

    assert response.status_code == 200
    body = response.json()
    assert body["metadata_removed"] is True and body["content_type"] == "image/jpeg"
    photo, thumbnail = decode(body["photo"]), decode(body["thumbnail"])
    for image in (photo, thumbnail):
        assert image.format == "JPEG"
        assert len(image.getexif()) == 0          # no GPS, no camera, no orientation tag left
        assert "exif" not in image.info
    assert (photo.width, photo.height) == (body["width"], body["height"]) == (300, 400)  # turned upright
    assert max(thumbnail.size) <= food_app.THUMBNAIL_SIDE
    assert (thumbnail.width, thumbnail.height) == (body["thumbnail_width"], body["thumbnail_height"])


def test_prepared_photo_is_shrunk_to_storage_size(client):
    big = image_bytes(size=(4000, 3000))
    body = client.post("/prepare-photo", files={"file": ("meal.jpg", big, "image/jpeg")}).json()
    assert max(body["width"], body["height"]) == food_app.STORED_PHOTO_SIDE


@pytest.mark.parametrize("content,content_type", [(b"", "image/jpeg"), (b"not an image", "image/jpeg"),
                                                  (image_bytes(), "application/pdf")])
def test_prepare_photo_rejects_invalid_uploads(client, content, content_type):
    response = client.post("/prepare-photo", files={"file": ("x", content, content_type)})
    assert response.status_code == 400


def test_predict_turns_sideways_phone_photos_upright(client, monkeypatch):
    seen = []
    monkeypatch.setattr(food_app, "check_quality", lambda image: seen.append(image.size) or
                        {"ok": True, "issues": [], "brightness": 0.5, "blur_score": 100.0})
    assert post(client, phone_photo_bytes()).status_code == 200
    assert seen == [(300, 400)]


@pytest.mark.parametrize("confidence,level", [(0.95, "high"), (0.80, "high"), (0.79, "medium"), (0.50, "medium"),
                                              (0.49, "low"), (0.0, "low")])
def test_confidence_level(confidence, level):
    assert food_app.confidence_level(confidence) == level


# --- Day 5: unsure recognition ----------------------------------------------------------------------------------------

def test_sure_guess_is_high(client):
    body = post(client, plate_bytes()).json()
    assert body["confidence"] >= 0.80 and body["confidence_level"] == "high"


def test_unsure_guess_is_low_and_still_offers_three_choices(client, monkeypatch):
    monkeypatch.setattr(food_app, "food_model", UnsureModel())
    body = post(client, plate_bytes()).json()
    assert body["confidence_level"] == "low"
    assert len(body["top_predictions"]) == 3              # the patient picks one of these
    assert body["requires_user_confirmation"] is True     # never saved without the patient
