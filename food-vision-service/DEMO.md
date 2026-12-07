# Food Vision: jüri demosu (Gün 7)

Sözleşme **1.2 donduruldu** (7 Aralık). Demodan önce yalnız demoyu bozan hatalar düzeltilir; yeni alan, yeni eşik,
yeni model yok. Bir eşik değişecekse önce `tools/e2e_check.py` yeniden çalıştırılır.

## Demo fotoğrafları

Git'e girmez (fotoğraflar bizim değil). Oluşturmak için:

```bash
python tools/make_demo_set.py --photos "<Grad foods>" --out "<Masaüstü>/DiaMate_Demo"
```

| Dosya | Beklenen cevap (7 Aralık) | Ne gösterir |
|---|---|---|
| `1_hamburger.jpg` | hamburger %93, `high` | Tek dokunuşla onay, porsiyon M hazır |
| `2_baklava.jpg` | baklava %89, `high` | Türk tatlısı, karbonhidrat yüksek |
| `3_yaprak_sarma.jpg` | yaprak_sarma %82, `high` | 24 Türk yemeği sınıfından biri |
| `4_lahmacun.jpg` | lahmacun %72, `medium` | 3 seçenek, en iyisi seçili |
| `5_manti_unsure.jpg` | manti %15, `low` | Model emin değil: hasta seçer, sistem uydurmaz |
| `6_dark.jpg` | `quality.issues: ["too_dark"]` | "Daha aydınlık bir yerde çek" uyarısı |
| `7_blurry.jpg` | `quality.issues: ["blurry"]` | "Telefonu sabit tut" uyarısı |

**Demoda kullanma:** mercimek çorbası, döner / tantuni, salata (katalogda yok ya da yanlış sınıf). Yemek olmayan
fotoğraf yalnız kapı modeli yüklüyse (`/api/health` → `"food_gate": true`) gösterilir.

## Akış (yaklaşık 4 dakika)

1. **Fotoğraf → tanıma** (`1_hamburger`): uygulamada fotoğraf çek / seç. Göster: en iyi 3 tahmin, güven,
   porsiyon S / M / L, karbonhidrat. "Hasta onaylamadan hiçbir şey kaydedilmez."
2. **Türk yemekleri** (`2_baklava`, `3_yaprak_sarma`): "Food-101'e 24 Türk yemeği ekledik; test doğruluğu
   top-1 %83.2, top-3 %93.7, Türk sınıflarında %87.7."
3. **Emin olmadığında** (`4_lahmacun`, `5_manti_unsure`): `medium` ve `low` farkı. "Model emin değilse tahmini
   hazır seçmiyor, hastaya soruyor; yanlış karbonhidrat kaydı diyabette tehlikeli."
4. **Kötü fotoğraf** (`6_dark`, `7_blurry`): hata değil, uyarı. "Servis 200 döner, uygulama yeniden çekim ister."
5. **Gizlilik:** "Saklanan fotoğraf `/prepare-photo`'dan geçer: EXIF ve GPS silinir, ev adresi veritabanına ve
   doktor paneline gitmez. Tanıma bellekte yapılır, fotoğraf diske yazılmaz."
6. **Geri bildirim:** hasta tahmini düzeltince `ai_feedback`'e model sürümüyle yazılır; modelin sahadaki
   doğruluğu tek sorguyla ölçülür.

## Jüri sorularına hazır cevaplar

| Soru | Cevap |
|---|---|
| Doğruluk nasıl ölçüldü? | Modelin hiç görmediği resmî test setinde (`reports/foodvision_test_results.json`); 14 gerçek fotoğrafta 10 doğru (`reports/e2e_2026-12-07.md`) |
| Katalogda olmayan yemek? | En yakın sınıfa gider; güven çoğunlukla düşük çıkar, hasta seçer ya da yazar |
| Yemek olmayan fotoğraf? | Ayrı küçük kapı modeli (Food-5K + Türk yemekleri, MobileNetV3); yoksa YOLO + güven kuralı |
| Neden GPU yok? | Sunucu CPU; bu bilgisayarda ResNet50 tek görüntü ~110 ms, kapı modeli ~30 ms (7 Aralık ölçümü). Tabakta birden fazla yemek varsa her bölge için bir geçiş daha |
| Model değişirse? | `model_version` ağırlık dosyasının SHA-256'sından; geri bildirimler sürüme göre ayrılır |

## Prova listesi (3 kez)

Her provada işaretle:

- [ ] `docker compose up -d --build` → `food-vision` **healthy**; `/api/health`'te `model_version: resnet50-3bc8900d`
- [ ] 7 demo fotoğrafı beklenen cevabı veriyor (tablo)
- [ ] Uygulamada onay → öğün kaydı → Smart Food Memory albümünde fotoğraf
- [ ] Süre ≤ 4 dakika
- [ ] **B planı:** Food Vision çökerse backend 503 döner, uygulamanın geri kalanı çalışır; yemeği elle ekleyerek
      devam et. Ekran kaydını yedek olarak hazır tut.
