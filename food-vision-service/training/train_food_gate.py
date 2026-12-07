"""Train the food / non-food gate for app.py: MobileNetV3-small, one output = P(food).

Data:
- Food-5K (2500 food + 2500 non-food photos; Kaggle "food5k-image-dataset"). Two layouts are understood:
  <split>/food + <split>/non_food folders, or flat <split>/ folders with "1_*.jpg" = food, "0_*.jpg" = non-food.
  Splits: training, validation, evaluation (the evaluation split is only used for the final numbers).
- Turkish food photos (TurkishFoods-25), added as "food" so the gate does not reject cig_kofte or manti:
  --extra-train (its train folder) and --extra-test (its test folder), any sub-folder layout.

The photo is prepared for prediction exactly like app.py (Resize(224, 224), ImageNet normalisation).

Colab (GPU), from food-vision-service/:

    python training/train_food_gate.py --food5k /content/Food-5K \\
        --extra-train /content/TurkishFoods-25/train --extra-test /content/TurkishFoods-25/test \\
        --out models/food_gate_mobilenetv3.pth

Prints accuracy, food recall, non-food recall and Turkish food recall on the evaluation split, a threshold table
(pick FOOD_VISION_GATE_THRESHOLD from it) and the SHA-256 of the saved weights.
"""

import argparse
import hashlib
import random
from pathlib import Path

import torch
import torch.nn as nn
from PIL import Image
from torch.utils.data import DataLoader, Dataset
from torchvision import models, transforms

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}
MEAN, STD = [0.485, 0.456, 0.406], [0.229, 0.224, 0.225]

train_transform = transforms.Compose([
    transforms.RandomResizedCrop(224, scale=(0.6, 1.0)),
    transforms.RandomHorizontalFlip(),
    transforms.ColorJitter(0.3, 0.3, 0.2),  # phone photos: dim kitchens, warm lamps
    transforms.ToTensor(),
    transforms.Normalize(MEAN, STD),
])
eval_transform = transforms.Compose([  # same as app.py food_transform
    transforms.Resize((224, 224)),
    transforms.ToTensor(),
    transforms.Normalize(MEAN, STD),
])


def images_in(folder: Path) -> list[Path]:
    return sorted(p for p in folder.rglob("*") if p.suffix.lower() in IMAGE_SUFFIXES)


def food5k_split(root: Path, split: str) -> list[tuple[Path, int]]:
    """(path, label) for one Food-5K split; label 1 = food, 0 = non-food."""
    folder = root / split
    if (folder / "food").is_dir():
        return [(p, 1) for p in images_in(folder / "food")] + [(p, 0) for p in images_in(folder / "non_food")]
    return [(p, int(p.name[0])) for p in images_in(folder) if p.name[:2] in ("0_", "1_")]


class Photos(Dataset):
    def __init__(self, samples, transform):
        self.samples, self.transform = samples, transform

    def __len__(self):
        return len(self.samples)

    def __getitem__(self, i):
        path, label = self.samples[i]
        return self.transform(Image.open(path).convert("RGB")), torch.tensor([float(label)])


def build_gate(pretrained: bool) -> nn.Module:
    """Must match app.build_gate (same layers, same output)."""
    weights = models.MobileNet_V3_Small_Weights.IMAGENET1K_V1 if pretrained else None
    model = models.mobilenet_v3_small(weights=weights)
    model.classifier[3] = nn.Linear(model.classifier[3].in_features, 1)
    return model


@torch.inference_mode()
def p_food(model, samples, device, batch_size) -> list[float]:
    model.eval()
    loader = DataLoader(Photos(samples, eval_transform), batch_size=batch_size, num_workers=2)
    return [p for x, _ in loader for p in torch.sigmoid(model(x.to(device))).squeeze(1).tolist()]


def report(name, scores, labels, threshold):
    food = [s >= threshold for s, y in zip(scores, labels) if y == 1]
    non_food = [s < threshold for s, y in zip(scores, labels) if y == 0]
    right = sum(food) + sum(non_food)
    parts = [f"{name}: accuracy {right / len(labels):.2%}"]
    if food:
        parts.append(f"food recall {sum(food) / len(food):.2%} ({len(food)})")
    if non_food:
        parts.append(f"non-food recall {sum(non_food) / len(non_food):.2%} ({len(non_food)})")
    print(", ".join(parts))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--food5k", type=Path, required=True)
    parser.add_argument("--extra-train", type=Path, help="more food photos for training (Turkish foods)")
    parser.add_argument("--extra-test", type=Path, help="more food photos for the final numbers only")
    parser.add_argument("--extra-max", type=int, default=1000, help="at most this many --extra-train photos")
    parser.add_argument("--out", type=Path, default=Path("models/food_gate_mobilenetv3.pth"))
    parser.add_argument("--epochs", type=int, default=5)
    parser.add_argument("--batch-size", type=int, default=64)
    parser.add_argument("--lr", type=float, default=3e-4)
    args = parser.parse_args()

    random.seed(42)
    torch.manual_seed(42)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    train = food5k_split(args.food5k, "training")
    val = food5k_split(args.food5k, "validation")
    test = food5k_split(args.food5k, "evaluation")
    turkish_test = [(p, 1) for p in images_in(args.extra_test)] if args.extra_test else []
    if args.extra_train:
        extra = [(p, 1) for p in images_in(args.extra_train)]
        train += random.sample(extra, min(len(extra), args.extra_max))
    print(f"train {len(train)} (food {sum(y for _, y in train)}), val {len(val)}, test {len(test)}, "
          f"Turkish test {len(turkish_test)}, device {device}")

    model = build_gate(pretrained=True).to(device)
    loader = DataLoader(Photos(train, train_transform), batch_size=args.batch_size, shuffle=True, num_workers=2)
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=1e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs * len(loader))
    # The extra Turkish photos make food the larger class; weigh food down so non-food is not under-learned.
    n_food = sum(y for _, y in train)
    loss_fn = nn.BCEWithLogitsLoss(pos_weight=torch.tensor([(len(train) - n_food) / n_food], device=device))

    best_accuracy, best_state = -1.0, None
    for epoch in range(1, args.epochs + 1):
        model.train()
        for x, y in loader:
            optimizer.zero_grad()
            loss_fn(model(x.to(device)), y.to(device)).backward()
            optimizer.step()
            scheduler.step()
        scores = p_food(model, val, device, args.batch_size)
        accuracy = sum((s >= 0.5) == y for s, (_, y) in zip(scores, val)) / len(val)
        print(f"epoch {epoch}: validation accuracy {accuracy:.2%}")
        if accuracy > best_accuracy:
            best_accuracy, best_state = accuracy, {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    model.load_state_dict(best_state)
    test_scores = p_food(model, test, device, args.batch_size)
    turkish_scores = p_food(model, turkish_test, device, args.batch_size) if turkish_test else []

    print("\nEvaluation split (never seen in training). Pick FOOD_VISION_GATE_THRESHOLD here:")
    for threshold in (0.3, 0.4, 0.5, 0.6, 0.7, 0.8):
        report(f"  threshold {threshold}", test_scores, [y for _, y in test], threshold)
        if turkish_scores:
            report("      Turkish foods", turkish_scores, [1] * len(turkish_scores), threshold)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    torch.save(best_state, args.out)
    digest = hashlib.sha256(args.out.read_bytes()).hexdigest()
    print(f"\nSaved {args.out} ({args.out.stat().st_size / 1e6:.1f} MB), SHA-256 {digest}")


if __name__ == "__main__":
    main()
