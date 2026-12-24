"""Food Vision API (Ayşenur): what food is on the plate, and where.

POST /predict-food takes one meal photo and answers in two parts:

- top_predictions: the whole photo classified by ResNet50 (Food-101 + 24 Turkish dishes, 125 classes, 77 % test
  accuracy). One plate, one dish: this is the answer.
- items: several foods on one plate. YOLO finds the food regions (bowl, pizza, sandwich, cake, fruit, ...) and each
  region is cropped and classified by the same ResNet50. Empty when YOLO is not available or finds nothing.

Only the backend calls it (POST /api/v1/ai/food -> FoodVisionClient). The photo is processed in memory and never
written to disk. Every answer is a suggestion: the patient must confirm it before anything is saved.
"""

import base64
import hashlib
import json
import logging
import os
import threading
from contextlib import asynccontextmanager
from io import BytesIO
from pathlib import Path

import torch
import torch.nn as nn
from fastapi import FastAPI, File, HTTPException, UploadFile
from PIL import Image, ImageFilter, ImageOps, ImageStat, UnidentifiedImageError
from torchvision import models, transforms

log = logging.getLogger("food-vision")

BASE_DIR = Path(__file__).resolve().parent
MODEL_DIR = Path(os.getenv("FOOD_VISION_MODEL_DIR", BASE_DIR / "models"))
CLASS_FILE = MODEL_DIR / "food_classes.json"
WEIGHT_FILE = MODEL_DIR / "best_resnet50_foodvision.pth"
# YOLO weights for finding several foods on one plate. Optional: without them items is always empty.
DETECTOR_FILE = Path(os.getenv("FOOD_VISION_DETECTOR", MODEL_DIR / "yolo26n.pt"))
MULTI_FOOD_ENABLED = os.getenv("FOOD_VISION_MULTI_FOOD", "true").lower() == "true"
# Food / non-food gate (MobileNetV3-small, one output = P(food)), trained on Food-5K plus Turkish food photos.
# Optional: without it is_food falls back to the rule in check_food.
GATE_FILE = Path(os.getenv("FOOD_VISION_GATE", MODEL_DIR / "food_gate_mobilenetv3.pth"))

# Content type -> Pillow format. The declared type is only a first filter; the bytes decide (see read_image).
ALLOWED_TYPES = {
    "image/jpeg": "JPEG",
    "image/png": "PNG",
    "image/webp": "WEBP",
}
MAX_FILE_SIZE = 5 * 1024 * 1024  # 5 MB, same as the backend
TOP_K = 3

# Decompression bombs: refuse photos above 50 MP (same limit as the backend) before decoding them.
MAX_PIXELS = 50_000_000
Image.MAX_IMAGE_PIXELS = MAX_PIXELS

# Multi-food detection. COCO classes that are a food or hold one (cups, glasses and the table are left out: they
# would crop drinks or the whole photo).
FOOD_REGION_CLASSES = {
    "bowl", "banana", "apple", "sandwich", "orange", "broccoli", "carrot", "hot dog", "pizza", "donut", "cake",
}
DETECTION_MIN_CONFIDENCE = 0.35  # below this YOLO mostly sees things that are not there (an orange on a pizza)
DETECTION_MIN_AREA = 0.03        # a region smaller than 3 % of the photo is too small to classify
DETECTION_MAX_OVERLAP = 0.5      # IoU above which two regions are the same food
MAX_ITEMS = 5
CROP_PADDING = 0.08              # a little context around the region helps the classifier

# Response contract (see CONTRACT.md). Raise the minor version when fields are added, the major one when a field is
# removed or changes meaning.
CONTRACT_VERSION = "1.2"

# Confidence level of the best guess, for the app's flow (see CONTRACT.md). "low" matches the backend's lowConfidence
# (FoodRecognitionService.LOW_CONFIDENCE = 0.50): the patient picks the dish from the top 3 or types it.
HIGH_CONFIDENCE = 0.80
LOW_CONFIDENCE = 0.50

# Stored photos (POST /prepare-photo): re-encoded without any metadata (EXIF, GPS, camera, date), turned upright.
STORED_PHOTO_SIDE = 1600
THUMBNAIL_SIDE = 320
JPEG_QUALITY = 85

# Food / non-food. A photo is food when YOLO found a food region, or when the gate model's P(food) (food_score) is at
# least GATE_THRESHOLD. Without the gate (fallback) the classifier's best guess must be FOOD_MIN_CONFIDENCE sure.
# Either way the contract (is_food, food_score) stays the same.
GATE_THRESHOLD = float(os.getenv("FOOD_VISION_GATE_THRESHOLD", "0.5"))
FOOD_MIN_CONFIDENCE = 0.50  # 0.30 let 15 of 26 non-food pictures through, see reports/qa_issue37_2026-12-19.md

# Photo quality is measured on a grey copy at most this many pixels per side, so the scores do not depend on the
# phone's camera resolution.
QUALITY_SIDE = 512
# Quality thresholds, set from measured photos (brightness 0..1, blur = Laplacian variance):
# sharp phone photos 536-880, the same photos blurred 30-36, plain wall/table close to 0.
MIN_BRIGHTNESS = 0.15  # below this the dish is lost in the dark (x0.1 exposure = 0.08)
MAX_BRIGHTNESS = 0.92  # above this the colours are burnt out (overexposed = 0.965)
MIN_BLUR_SCORE = 40.0  # low enough to keep soups and purees, high enough to catch a shaken photo
# Laplacian kernel: large values at sharp edges, near zero on smooth areas. Its variance is the blur score.
LAPLACIAN = ImageFilter.Kernel((3, 3), [0, 1, 0, 1, -4, 1, 0, 1, 0], scale=1, offset=128)

DEVICE = torch.device("cpu")

food_transform = transforms.Compose([
    transforms.Resize((224, 224)),
    transforms.ToTensor(),
    transforms.Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]),
])

# Filled at startup (lifespan). Tests replace them with small fakes.
food_classes: list[str] = []
food_model: nn.Module | None = None
detector = None  # ultralytics YOLO, or None
food_gate: nn.Module | None = None  # food / non-food model, or None (then the fallback rule)
model_version = "unknown"  # "resnet50-" + first 8 hex digits of the weights' SHA-256
# The ultralytics predictor is not thread-safe; FastAPI runs predict_food in a thread pool.
detector_lock = threading.Lock()


def load_model() -> tuple[list[str], nn.Module]:
    with open(CLASS_FILE, "r", encoding="utf-8") as f:
        classes = json.load(f)

    model = models.resnet50(weights=None)
    model.fc = nn.Linear(2048, len(classes))
    model.load_state_dict(torch.load(WEIGHT_FILE, map_location=DEVICE, weights_only=True))
    model.to(DEVICE)
    model.eval()
    return classes, model


def weights_version(path: Path) -> str:
    """Names the weights by their content, so every answer (and every ai_feedback row) says which model made it."""
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
    return f"resnet50-{digest.hexdigest()[:8]}"


def build_gate() -> nn.Module:
    """MobileNetV3-small with one output (logit of P(food)). Must match the architecture used in training."""
    model = models.mobilenet_v3_small(weights=None)
    model.classifier[3] = nn.Linear(model.classifier[3].in_features, 1)
    return model


def load_gate() -> nn.Module | None:
    """The food / non-food gate, or None (then is_food uses the fallback rule)."""
    if not GATE_FILE.is_file():
        log.warning("No food gate at %s: is_food uses the fallback rule", GATE_FILE)
        return None
    try:
        model = build_gate()
        model.load_state_dict(torch.load(GATE_FILE, map_location=DEVICE, weights_only=True))
        return model.to(DEVICE).eval()
    except Exception:
        log.exception("Food gate could not be loaded: is_food uses the fallback rule")
        return None


def load_detector():
    """YOLO for several foods on one plate, or None (then only the whole photo is classified)."""
    if not MULTI_FOOD_ENABLED:
        return None
    if not DETECTOR_FILE.is_file():
        log.warning("No detector weights at %s: multi-food detection is off", DETECTOR_FILE)
        return None
    try:
        from ultralytics import YOLO

        return YOLO(str(DETECTOR_FILE))
    except Exception:
        log.exception("Detector could not be loaded: multi-food detection is off")
        return None


@asynccontextmanager
async def lifespan(_: FastAPI):
    global food_classes, food_model, detector, model_version, food_gate
    food_classes, food_model = load_model()
    model_version = weights_version(WEIGHT_FILE)
    detector = load_detector()
    food_gate = load_gate()
    print(f"ResNet50 {model_version} loaded successfully! Classes: {len(food_classes)}. "
          f"Multi-food detection: {'on' if detector is not None else 'off'}. "
          f"Food gate: {'on' if food_gate is not None else 'off (fallback rule)'}")
    yield


app = FastAPI(title="Food Vision API", lifespan=lifespan)


@app.get("/")
def home():
    return {"message": "Food Vision API is running!"}


@app.get("/api/health")
def health():
    if food_model is None:
        raise HTTPException(status_code=503, detail="Model not loaded.")
    return {
        "status": "healthy",
        "service": "Food Vision API",
        "classes": len(food_classes),
        "multi_food": detector is not None,
        "food_gate": food_gate is not None,
        "model_version": model_version,
        "contract_version": CONTRACT_VERSION,
    }


def read_image(file: UploadFile) -> Image.Image:
    """Checks the upload and returns it as an RGB image, or raises 400/413."""
    if file.content_type not in ALLOWED_TYPES:
        raise HTTPException(status_code=400, detail="Only JPG, PNG, and WEBP images are allowed.")

    contents = file.file.read(MAX_FILE_SIZE + 1)
    if not contents:
        raise HTTPException(status_code=400, detail="The uploaded file is empty.")
    if len(contents) > MAX_FILE_SIZE:
        raise HTTPException(status_code=413, detail="Image must be 5 MB or smaller.")

    try:
        probe = Image.open(BytesIO(contents))
        image_format = probe.format
        # Pillow only warns between 1x and 2x MAX_IMAGE_PIXELS, so check the header size ourselves before decoding.
        if probe.width * probe.height > MAX_PIXELS:
            raise HTTPException(status_code=400, detail="Image resolution is too large.")
        probe.verify()
        if image_format not in ALLOWED_TYPES.values():
            raise HTTPException(status_code=400, detail="Unsupported image format.")
        # Phones save portrait photos sideways with an EXIF "turn me" tag; apply it so the model sees the dish upright.
        return ImageOps.exif_transpose(Image.open(BytesIO(contents))).convert("RGB")
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError):
        raise HTTPException(status_code=400, detail="Invalid or corrupted image file.")


def confidence_level(confidence: float) -> str:
    """"high", "medium" or "low" for the best guess's confidence."""
    if confidence >= HIGH_CONFIDENCE:
        return "high"
    if confidence >= LOW_CONFIDENCE:
        return "medium"
    return "low"


def jpeg_base64(image: Image.Image, side: int) -> tuple[str, int, int]:
    """The image shrunk to at most side x side and saved as a fresh JPEG: only pixels, no EXIF / GPS / ICC data."""
    copy = image.copy()
    copy.thumbnail((side, side))
    buffer = BytesIO()
    copy.save(buffer, format="JPEG", quality=JPEG_QUALITY, optimize=True)
    return base64.b64encode(buffer.getvalue()).decode("ascii"), copy.width, copy.height


def measure_quality(image: Image.Image) -> tuple[float, float]:
    """(brightness 0..1, blur score) of the photo. Blur score: variance of the Laplacian, low = blurry or flat.

    Measured on real phone photos: sharp ~500-900, the same photos blurred (Gaussian r=3) ~30-36, one flat colour 0.
    """
    grey = image.convert("L")
    grey.thumbnail((QUALITY_SIDE, QUALITY_SIDE))
    brightness = ImageStat.Stat(grey).mean[0] / 255
    edges = grey.filter(LAPLACIAN)
    # Pillow leaves the 1-pixel border unfiltered; it would add a large false variance.
    edges = edges.crop((1, 1, edges.width - 1, edges.height - 1))
    return brightness, ImageStat.Stat(edges).var[0]


def quality_issues(brightness: float, blur_score: float) -> list[str]:
    """What is wrong with the photo for food recognition, as codes the app turns into a message. Empty = usable.

    Codes: "too_dark", "too_bright", "blurry".
    """
    issues = []
    if brightness < MIN_BRIGHTNESS:
        issues.append("too_dark")
    elif brightness > MAX_BRIGHTNESS:
        issues.append("too_bright")
    # A dark photo always scores low on blur, so "blurry" there would be a second, wrong reason.
    if blur_score < MIN_BLUR_SCORE and "too_dark" not in issues:
        issues.append("blurry")
    return issues


def check_quality(image: Image.Image) -> dict:
    brightness, blur_score = measure_quality(image)
    issues = quality_issues(brightness, blur_score)
    return {
        "ok": not issues,
        "issues": issues,
        "brightness": round(brightness, 3),
        "blur_score": round(blur_score, 1),
    }


def gate_score(image: Image.Image) -> float:
    """P(food) from the gate model, 0..1."""
    with torch.inference_mode():
        logit = food_gate(food_transform(image).unsqueeze(0).to(DEVICE))
    return torch.sigmoid(logit).item()


def decide_is_food(score: float, regions: list[dict]) -> bool:
    """Final food / non-food decision from the gate's P(food) and the YOLO food regions found on the photo.

    A YOLO food region is enough: the gate scores a very dark meal as non-food, and the app would then say "no food"
    instead of "too dark".
    """
    return bool(regions) or score >= GATE_THRESHOLD


def check_food(image: Image.Image, top_predictions: list[dict], regions: list[dict]) -> tuple[bool, float]:
    """(is_food, food_score). The gate model when it is loaded, else the fallback rule (see FOOD_MIN_CONFIDENCE)."""
    if food_gate is not None:
        score = gate_score(image)
        return decide_is_food(score, regions), score
    food_score = top_predictions[0]["confidence"]
    return bool(regions) or food_score >= FOOD_MIN_CONFIDENCE, food_score


def iou(a: list[float], b: list[float]) -> float:
    """Intersection over union of two [x1, y1, x2, y2] boxes."""
    ix = max(0.0, min(a[2], b[2]) - max(a[0], b[0]))
    iy = max(0.0, min(a[3], b[3]) - max(a[1], b[1]))
    inter = ix * iy
    union = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
    return inter / union if union > 0 else 0.0


def select_regions(detections: list[dict], width: int, height: int) -> list[dict]:
    """Keeps the food regions worth classifying: food classes, confident, big enough, not duplicates.

    detections: [{"label": "bowl", "confidence": 0.8, "box": [x1, y1, x2, y2] in pixels}, ...].
    """
    area = float(width * height)
    candidates = sorted(
        (d for d in detections
         if d["label"] in FOOD_REGION_CLASSES
         and d["confidence"] >= DETECTION_MIN_CONFIDENCE
         and (d["box"][2] - d["box"][0]) * (d["box"][3] - d["box"][1]) / area >= DETECTION_MIN_AREA),
        key=lambda d: d["confidence"],
        reverse=True,
    )
    kept: list[dict] = []
    for d in candidates:
        if all(iou(d["box"], k["box"]) <= DETECTION_MAX_OVERLAP for k in kept):
            kept.append(d)
        if len(kept) == MAX_ITEMS:
            break
    return kept


def detect_regions(image: Image.Image) -> list[dict]:
    if detector is None:
        return []
    try:
        with detector_lock:
            result = detector.predict(image, verbose=False, conf=DETECTION_MIN_CONFIDENCE)[0]
        detections = [
            {
                "label": result.names[int(box.cls)],
                "confidence": float(box.conf),
                "box": [float(v) for v in box.xyxy[0].tolist()],
            }
            for box in result.boxes
        ]
    except Exception:
        # The whole-photo answer still works; multi-food is an extra.
        log.exception("Detection failed")
        return []
    return select_regions(detections, image.width, image.height)


def crop(image: Image.Image, box: list[float]) -> Image.Image:
    x1, y1, x2, y2 = box
    pad_x, pad_y = (x2 - x1) * CROP_PADDING, (y2 - y1) * CROP_PADDING
    return image.crop((
        max(0, int(x1 - pad_x)), max(0, int(y1 - pad_y)),
        min(image.width, int(x2 + pad_x)), min(image.height, int(y2 + pad_y)),
    ))


def classify(images: list[Image.Image]) -> list[list[dict]]:
    """Top-3 guesses for each image, in one batch."""
    batch = torch.stack([food_transform(img) for img in images]).to(DEVICE)
    with torch.inference_mode():
        probabilities = torch.softmax(food_model(batch), dim=1)
        top_probabilities, top_indices = torch.topk(probabilities, k=min(TOP_K, len(food_classes)), dim=1)
    return [
        [
            {"food": food_classes[index.item()], "confidence": round(probability.item(), 4)}
            for probability, index in zip(top_probabilities[row], top_indices[row])
        ]
        for row in range(len(images))
    ]


# Plain `def`, not `async def`: FastAPI runs it in a thread pool, so one slow model pass does not block other
# requests (the event loop stays free).
@app.post("/predict-food")
def predict_food(file: UploadFile = File(...)):
    if food_model is None:
        raise HTTPException(status_code=503, detail="Model not loaded.")

    image = read_image(file)
    quality = check_quality(image)
    regions = detect_regions(image)

    try:
        guesses = classify([image] + [crop(image, r["box"]) for r in regions])
    except Exception:
        raise HTTPException(status_code=500, detail="Food classification failed.")

    top_predictions = guesses[0]
    items = [
        {
            # Normalised to 0..1 so the app can draw it on any size of the photo.
            "box": [round(region["box"][0] / image.width, 4), round(region["box"][1] / image.height, 4),
                    round(region["box"][2] / image.width, 4), round(region["box"][3] / image.height, 4)],
            "detector_label": region["label"],
            "detector_confidence": round(region["confidence"], 4),
            "top_predictions": item_guesses,
        }
        for region, item_guesses in zip(regions, guesses[1:])
    ]

    is_food, food_score = check_food(image, top_predictions, regions)

    # A photo that is not food or is too poor still gets its guesses: the answer is 200 and the backend / app decide
    # what to show ("this does not look like food", "retake in better light"). 4xx stays for broken requests.
    return {
        "success": True,
        "contract_version": CONTRACT_VERSION,
        "model": "ResNet50",
        "model_version": model_version,
        "is_food": is_food,
        "food_score": round(food_score, 4),
        "quality": quality,
        "confidence_level": confidence_level(top_predictions[0]["confidence"]),
        "predicted_food": top_predictions[0]["food"],
        "confidence": top_predictions[0]["confidence"],
        "top_predictions": top_predictions,
        "items": items,
        "multiple_foods": len(items) >= 2,
        "requires_user_confirmation": True,
    }


@app.post("/prepare-photo")
def prepare_photo(file: UploadFile = File(...)):
    """The photo as it may be stored in Smart Food Memory: upright, at most 1600 px, and a 320 px thumbnail for lists.

    Both are new JPEGs built from the pixels only, so EXIF data (GPS position, phone model, date) never reaches the
    database. Same upload checks as /predict-food. Needs no model.
    """
    image = read_image(file)
    photo, width, height = jpeg_base64(image, STORED_PHOTO_SIDE)
    thumbnail, thumb_width, thumb_height = jpeg_base64(image, THUMBNAIL_SIDE)
    return {
        "success": True,
        "contract_version": CONTRACT_VERSION,
        "content_type": "image/jpeg",
        "photo": photo,
        "width": width,
        "height": height,
        "thumbnail": thumbnail,
        "thumbnail_width": thumb_width,
        "thumbnail_height": thumb_height,
        "metadata_removed": True,
    }
