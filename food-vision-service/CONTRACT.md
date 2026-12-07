# Food Vision cevap sözleşmesi (v1.2)

**Durum: 1.2 donduruldu (7 Aralık 2026, jüri öncesi).** `POST /predict-food` ve `POST /prepare-photo` cevaplarının alanları. Backend (`FoodVisionClient` → `FastApiFoodResult`) ve uygulama bu belgeye göre
yazılır. Alan adları **snake_case**.

**Kural:** sözleşme yalnız **genişler**. Yeni alan eklenebilir; var olan bir alanın adı, tipi ya da anlamı
`contract_version` ana sürümü (2.0) değişmeden değişmez. Backend bilinmeyen alanları yok sayar
(`@JsonIgnoreProperties(ignoreUnknown = true)`), bu yüzden 1.1 ve 1.2'deki eklemeler 1.0 kullanan kodu bozmaz.

## `POST /predict-food`: örnek

```json
{
  "success": true,
  "contract_version": "1.2",
  "model": "ResNet50",
  "model_version": "resnet50-3bc8900d",
  "is_food": true,
  "food_score": 0.5207,
  "quality": {"ok": true, "issues": [], "brightness": 0.612, "blur_score": 702.4},
  "confidence_level": "medium",
  "predicted_food": "pizza",
  "confidence": 0.5207,
  "top_predictions": [
    {"food": "pizza", "confidence": 0.5207},
    {"food": "lasagna", "confidence": 0.1033},
    {"food": "bruschetta", "confidence": 0.0412}
  ],
  "items": [
    {"box": [0.3593, 0.1637, 0.6451, 0.7603], "detector_label": "pizza", "detector_confidence": 0.91,
     "top_predictions": [{"food": "pizza", "confidence": 0.9954}]}
  ],
  "multiple_foods": false,
  "requires_user_confirmation": true
}
```

## Alanlar

| Alan | Tip | Sürüm | Anlamı |
|---|---|---|---|
| `success` | bool | 1.0 | 200 cevaplarında her zaman `true` |
| `contract_version` | string | 1.1 | Bu belgenin sürümü (`"1.2"`) |
| `model` | string | 1.0 | Mimari adı (`"ResNet50"`) |
| `model_version` | string | 1.1 | `resnet50-` + ağırlık dosyasının SHA-256'sının ilk 8 karakteri. Aynı dosya → aynı sürüm. Geri bildirim kayıtlarında (`ai_feedback`) hangi modelin tahmin ettiğini gösterir |
| `is_food` | bool | 1.1 | Fotoğrafta yemek var mı. `false` ise tahminler anlamsızdır; uygulama yeniden çekim ister |
| `food_score` | float 0..1 | 1.1 | `is_food` kararının dayandığı skor. Kapı modeli yüklüyse (`/api/health` → `food_gate: true`) onun P(yemek) değeri ve eşik `FOOD_VISION_GATE_THRESHOLD` (0.5); değilse en iyi tahminin güveni ve kural: YOLO yemek bölgesi buldu ya da ≥ 0.30 |
| `quality.ok` | bool | 1.1 | `issues` boşsa `true` |
| `quality.issues` | string[] | 1.1 | `"too_dark"`, `"too_bright"`, `"blurry"` (karanlık fotoğrafa ayrıca `"blurry"` denmez) |
| `quality.brightness` | float 0..1 | 1.1 | Ortalama parlaklık. Eşikler: < 0.15 karanlık, > 0.92 aşırı parlak |
| `quality.blur_score` | float ≥ 0 | 1.1 | Laplacian varyansı (en fazla 512 px gri kopya üzerinde). < 40 bulanık. Net telefon fotoğrafları ~500–900 |
| `predicted_food` | string | 1.0 | En iyi tahmin (`food_classes.json` adı, ör. `"cig_kofte"`) |
| `confidence` | float 0..1 | 1.0 | En iyi tahminin güveni. Backend < 0.50 ise `lowConfidence` döner |
| `confidence_level` | string | 1.2 | `"high"` (≥ 0.80), `"medium"` (0.50–0.80), `"low"` (< 0.50, backend'in `lowConfidence`'ı ile aynı sınır). Uygulama akışı ve porsiyon için aşağıya bakın |
| `top_predictions` | {food, confidence}[] | 1.0 | Bütün fotoğraf için en iyi 3 tahmin |
| `items` | object[] | 1.0 | Tabaktaki yemek bölgeleri (en fazla 5). `box` = [x1, y1, x2, y2], 0..1 |
| `multiple_foods` | bool | 1.0 | 2 ya da daha fazla bölge varsa `true` |
| `requires_user_confirmation` | bool | 1.0 | Her zaman `true`: hasta onaylamadan öğün kaydedilmez |

## Güven seviyesi → uygulama akışı ve porsiyon

| `confidence_level` | Uygulama ne yapar | Porsiyon (S / M / L, `food_catalog`'dan) |
|---|---|---|
| `high` | Tahmini önceden seçili gösterir, hasta tek dokunuşla onaylar | Varsayılan **M** seçili |
| `medium` | İlk 3 tahmini gösterir, en iyisi önceden seçili | Varsayılan **M**, hasta değiştirebilir |
| `low` | Seçili tahmin yok: hasta 3 seçenekten birini seçer ya da yemeği yazar | Yemek seçilmeden porsiyon gösterilmez |

Her durumda `requires_user_confirmation: true`: hasta onaylamadan öğün ve karbonhidrat kaydedilmez.

## Kötü fotoğraf hata değildir

Yemek olmayan (`is_food: false`) ya da kalitesi düşük (`quality.ok: false`) fotoğraflar **200** döner ve bütün alanlar
doludur. Böylece uygulama hata ekranı yerine "tekrar çek" uyarısı gösterebilir; hasta isterse yine de tahminlerden
birini seçebilir.

| Durum | Uygulamada önerilen mesaj |
|---|---|
| `is_food: false` | "Bu fotoğrafta yemek bulamadık. Tabağını yakından tekrar çeker misin?" |
| `too_dark` | "Fotoğraf çok karanlık, daha aydınlık bir yerde dene." |
| `too_bright` | "Fotoğraf çok parlak, flaşı kapatmayı dene." |
| `blurry` | "Fotoğraf bulanık, telefonu sabit tutup tekrar çek." |

## `POST /prepare-photo`: saklanacak fotoğraf (EXIF / GPS silinmiş) ve küçük önizleme

Smart Food Memory albümüne kaydedilecek fotoğraf **bu uçtan** geçmelidir; telefonun gönderdiği orijinal dosya
saklanmamalıdır. Aynı yükleme kontrolleri (tür, 5 MB, 50 MP, bozuk dosya) uygulanır, model gerekmez.

```json
{
  "success": true, "contract_version": "1.2", "content_type": "image/jpeg",
  "photo": "<base64 JPEG>", "width": 1600, "height": 1067,
  "thumbnail": "<base64 JPEG>", "thumbnail_width": 320, "thumbnail_height": 213,
  "metadata_removed": true
}
```

- Fotoğraf pikselden **yeni bir JPEG** olarak yazılır: EXIF (GPS konumu, telefon modeli, tarih) hiçbir şekilde
  kalmaz. Ev adresi veritabanına ve doktor paneline sızmaz.
- Telefonun "yan çekilmiş" bilgisi (EXIF Orientation) önce uygulanır: fotoğraf dik saklanır. `/predict-food` da
  aynı düzeltmeyi yapar, böylece model yemeği dik görür.
- `photo` en fazla 1600 px, `thumbnail` en fazla 320 px (liste ve albüm görünümü için), kalite 85.

## Geri bildirim (`ai_feedback`, Gün 4)

Hasta bir tahmini onayladığında ya da düzelttiğinde backend şu kaydı yazar. Bütün değerler `/predict-food`
cevabından ve hastanın seçiminden gelir; Food Vision'a ayrıca istek gerekmez.

| Sütun | Kaynak | Not |
|---|---|---|
| `id`, `user_id`, `meal_log_id` | backend | `meal_log_id` öğün kaydedilmediyse boş |
| `predicted_food` | `predicted_food` | |
| `confidence` | `confidence` | |
| `confidence_level` | `confidence_level` | |
| `is_food`, `food_score` | aynı adlı alanlar | Yanlış "yemek değil" kararlarını bulmak için |
| `corrected_food` | hastanın seçimi | Tahmini aynen onayladıysa `predicted_food` ile aynı |
| `was_correct` | `predicted_food = corrected_food` | Model doğruluğu tek sorguyla ölçülür |
| `model_version` | `model_version` | Model değişince eski ve yeni hatalar karışmaz |
| `created_at` | backend | |

Önerilen migration (Melih, main'deki son sürüm V13):

```sql
-- V14__create_ai_feedback.sql
CREATE TABLE ai_feedback (
    id               BIGSERIAL PRIMARY KEY,
    user_id          BIGINT       NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    meal_log_id      BIGINT       REFERENCES meal_logs (id) ON DELETE SET NULL,
    predicted_food   VARCHAR(100) NOT NULL,
    confidence       NUMERIC(5,4) NOT NULL CHECK (confidence BETWEEN 0 AND 1),
    confidence_level VARCHAR(10)  NOT NULL CHECK (confidence_level IN ('high', 'medium', 'low')),
    is_food          BOOLEAN      NOT NULL,
    food_score       NUMERIC(5,4) NOT NULL,
    corrected_food   VARCHAR(100) NOT NULL,
    was_correct      BOOLEAN      NOT NULL,
    model_version    VARCHAR(40)  NOT NULL,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now()
);
CREATE INDEX ai_feedback_model_version_idx ON ai_feedback (model_version, was_correct);
```

Fotoğrafın kendisi bu tabloya yazılmaz (gizlilik; fotoğraf yalnız `/prepare-photo` çıktısı olarak albümde).

## Hatalar (yalnız bozuk istekler)

| Kod | Ne zaman |
|---|---|
| 400 | Tür JPG/PNG/WEBP değil, dosya boş ya da bozuk, çözünürlük > 50 MP |
| 413 | Dosya > 5 MB |
| 500 | Sınıflandırma beklenmedik şekilde başarısız oldu |
| 503 | Model yüklenmedi |

Hata gövdesi FastAPI biçimindedir: `{"detail": "..."}`.

## Sürüm geçmişi

| Sürüm | Değişiklik |
|---|---|
| 1.2 | `confidence_level` eklendi; `POST /prepare-photo` (EXIF / GPS silinmiş fotoğraf + thumbnail); fotoğraflar EXIF yönüne göre döndürülür; `/api/health` → `food_gate` |
| 1.1 | `contract_version`, `model_version`, `is_food`, `food_score`, `quality` eklendi. `/api/health` sürümleri de döner |
| 1.0 | `predicted_food`, `confidence`, `top_predictions`, `items`, `multiple_foods` |

## Yemek / yemek değil kapı modeli

`models/food_gate_mobilenetv3.pth` (Git'te yok, ~6 MB) varsa `is_food` onunla verilir; yoksa yukarıdaki kural.
Eğitim: `training/train_food_gate.py` (Food-5K + TurkishFoods-25, MobileNetV3-small, Colab'da ~10 dk). Betik
sonunda eşik tablosu ve dosyanın SHA-256'sı yazılır.
