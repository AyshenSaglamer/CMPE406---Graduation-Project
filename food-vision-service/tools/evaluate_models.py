"""Compare trained food models on the same 125-class test set and pick the best one.

Every candidate is measured the way the service uses it (app.py): Resize(224, 224), ImageNet normalisation, CPU or GPU,
top-3 guesses. Reported per model:

- top-1 and top-3 accuracy (the app shows 3 guesses, so top-3 is what the patient experiences),
- the same for the Food-101 and the Turkish classes separately, and macro-F1 for each part (small Turkish classes are
  not drowned by the 101 large ones),
- CPU time per photo and the file size (the server has no GPU).

Usage (Colab or locally):

    python evaluate_models.py --test-dir /content/data/test --classes food_classes.json \\
        --model resnet50=best_resnet50_foodvision.pth --model efficientnet_b2=best_effnet_b2.pth

--test-dir is an ImageFolder: one folder per class, named exactly like food_classes.json ("apple_pie", "cig_kofte").
The model files are state_dicts (torch.save(model.state_dict(), ...)) of a torchvision architecture whose last layer
was replaced by a 125-output linear layer.
"""

import argparse
import json
import time
from pathlib import Path

import torch
import torch.nn as nn
from PIL import Image
from torchvision import models, transforms

# The 24 TurkishFoods-25 classes of the model (baklava is shared with Food-101 and counted there).
TURKISH = {
    "asure", "biber_dolmasi", "borek", "cig_kofte", "enginar", "et_sote", "gozleme", "hamsi", "hunkar_begendi",
    "icli_kofte", "ispanak", "izmir_kofte", "karniyarik", "kebap", "kisir", "kuru_fasulye", "lahmacun", "lokum",
    "manti", "mucver", "pirinc_pilavi", "simit", "taze_fasulye", "yaprak_sarma",
}

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp", ".bmp"}

# Same preprocessing as food-vision-service/app.py.
TRANSFORM = transforms.Compose([
    transforms.Resize((224, 224)),
    transforms.ToTensor(),
    transforms.Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225]),
])


def build(arch: str, num_classes: int) -> nn.Module:
    """A torchvision architecture with its classifier replaced by a num_classes-output layer."""
    model = getattr(models, arch)(weights=None)
    if hasattr(model, "fc") and isinstance(model.fc, nn.Linear):  # resnet, regnet
        model.fc = nn.Linear(model.fc.in_features, num_classes)
    elif hasattr(model, "classifier"):  # efficientnet, mobilenet, convnext, densenet
        head = model.classifier
        if isinstance(head, nn.Linear):
            model.classifier = nn.Linear(head.in_features, num_classes)
        else:
            last = max(i for i, layer in enumerate(head) if isinstance(layer, nn.Linear))
            head[last] = nn.Linear(head[last].in_features, num_classes)
    elif hasattr(model, "heads"):  # vision transformer
        model.heads.head = nn.Linear(model.heads.head.in_features, num_classes)
    else:
        raise ValueError(f"Do not know how to replace the classifier of {arch}")
    return model


def load(arch: str, path: Path, num_classes: int, device: torch.device) -> nn.Module:
    state = torch.load(path, map_location=device, weights_only=True)
    if isinstance(state, dict) and "model_state_dict" in state:  # a training checkpoint, not only the weights
        state = state["model_state_dict"]
    model = build(arch, num_classes)
    model.load_state_dict(state)
    return model.to(device).eval()


def test_images(test_dir: Path, classes: list[str]) -> list[tuple[Path, int]]:
    index = {name: i for i, name in enumerate(classes)}
    unknown = [d.name for d in test_dir.iterdir() if d.is_dir() and d.name not in index]
    if unknown:
        raise ValueError(f"Test folders that are not classes of the model: {unknown[:10]}")
    return sorted(
        (path, index[path.parent.name])
        for path in test_dir.glob("*/*")
        if path.suffix.lower() in IMAGE_SUFFIXES
    )


def macro_f1(truth: list[int], guess: list[int], labels: set[int]) -> float:
    """F1 averaged over the classes of this part that occur in the answers or the guesses (like scikit-learn)."""
    scores = []
    for label in labels & (set(truth) | set(guess)):
        tp = sum(1 for t, g in zip(truth, guess) if t == label and g == label)
        fp = sum(1 for t, g in zip(truth, guess) if t != label and g == label)
        fn = sum(1 for t, g in zip(truth, guess) if t == label and g != label)
        scores.append(0.0 if tp == 0 else 2 * tp / (2 * tp + fp + fn))
    return sum(scores) / len(scores) if scores else 0.0


@torch.inference_mode()
def evaluate(model: nn.Module, images: list[tuple[Path, int]], classes: list[str], device: torch.device,
             batch_size: int) -> dict:
    truth, top1, top3 = [], [], []
    for start in range(0, len(images), batch_size):
        chunk = images[start:start + batch_size]
        batch = torch.stack([TRANSFORM(Image.open(p).convert("RGB")) for p, _ in chunk]).to(device)
        best = model(batch).topk(3, dim=1).indices.cpu()
        for (_, label), row in zip(chunk, best):
            truth.append(label)
            top1.append(int(row[0]))
            top3.append(label in row.tolist())

    turkish = {i for i, name in enumerate(classes) if name in TURKISH}
    food101 = set(range(len(classes))) - turkish

    def part(labels: set[int]) -> dict:
        rows = [i for i, t in enumerate(truth) if t in labels]
        if not rows:
            return {"images": 0}
        return {
            "images": len(rows),
            "top1": round(100 * sum(top1[i] == truth[i] for i in rows) / len(rows), 2),
            "top3": round(100 * sum(top3[i] for i in rows) / len(rows), 2),
            "macro_f1": round(100 * macro_f1([truth[i] for i in rows], [top1[i] for i in rows], labels), 2),
        }

    return {"all": part(turkish | food101), "food101": part(food101), "turkish": part(turkish)}


@torch.inference_mode()
def cpu_ms_per_photo(model: nn.Module, runs: int = 20) -> float:
    model = model.to("cpu")
    photo = torch.zeros(1, 3, 224, 224)
    model(photo)  # warm-up
    start = time.perf_counter()
    for _ in range(runs):
        model(photo)
    return round(1000 * (time.perf_counter() - start) / runs, 1)


def choose_best(results: list[dict]) -> dict:
    """The model to ship. Each result: {"name", "all", "food101", "turkish", "cpu_ms", "size_mb"}."""
    # TODO(human)
    raise NotImplementedError


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--test-dir", type=Path, required=True)
    parser.add_argument("--classes", type=Path, required=True, help="food_classes.json of the models")
    parser.add_argument("--model", action="append", required=True, metavar="ARCH=PATH",
                        help="e.g. resnet50=best_resnet50_foodvision.pth (repeat for each candidate)")
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--out", type=Path, default=Path("model_comparison.json"))
    args = parser.parse_args()

    classes = json.loads(args.classes.read_text(encoding="utf-8"))
    images = test_images(args.test_dir, classes)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"{len(images)} test images, {len(classes)} classes, device {device}")

    results = []
    for spec in args.model:
        arch, _, path = spec.partition("=")
        path = Path(path)
        model = load(arch, path, len(classes), device)
        result = {"name": f"{arch} ({path.name})", **evaluate(model, images, classes, device, args.batch_size),
                  "cpu_ms": cpu_ms_per_photo(model), "size_mb": round(path.stat().st_size / 2**20, 1)}
        results.append(result)
        print(json.dumps(result))

    print(f"\n{'model':40} {'top1':>6} {'top3':>6} {'TR top1':>8} {'TR F1':>6} {'101 F1':>7} {'CPU ms':>7} {'MB':>6}")
    for r in results:
        print(f"{r['name']:40} {r['all']['top1']:6} {r['all']['top3']:6} {r['turkish'].get('top1', '-'):8} "
              f"{r['turkish'].get('macro_f1', '-'):6} {r['food101'].get('macro_f1', '-'):7} {r['cpu_ms']:7} "
              f"{r['size_mb']:6}")

    best = choose_best(results)
    print(f"\nChosen: {best['name']}")
    args.out.write_text(json.dumps({"results": results, "chosen": best["name"]}, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
