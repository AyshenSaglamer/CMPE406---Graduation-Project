# DiaMate demo: tek konteyner

Bütün sistem tek bir Docker konteynerinde: PostgreSQL 17, Spring Boot backend, AI servisi (risk tahmini, sesli kayıt),
**Food Vision (yemek fotoğrafı tanıma: ResNet50 + YOLO)**, doktor ve admin web paneli, Nginx (HTTPS). İçeride
`supervisord` hepsini başlatır. Veri `Database/docker/demo` betikleriyle yüklenir: 12 demo hesabı, 90 günlük veri.

> Yalnız demo içindir: tek konteyner, kendinden imzalı sertifika, şifresi herkesçe bilinen demo hesapları.

## Çalıştırma

```bash
docker run -d --name diamate-demo-aio -p 8443:443 -v diamate-demo-aio:/data diamate-demo-all-in-one
```

İlk açılışta veritabanı yüklenir; hepsi yaklaşık 30 saniyede hazır olur (sonraki açılışlar yaklaşık 15 saniye). Hazır olduğunda
`docker ps` konteyneri **healthy** gösterir. İlerlemeyi izlemek için:

```bash
docker logs -f diamate-demo-aio
```

| Ne | Adres |
|---|---|
| Web paneli (doktor, admin) | https://localhost:8443/panel/ |
| API | https://localhost:8443/api/v1 |
| Swagger UI | https://localhost:8443/swagger-ui.html |
| Sağlık | https://localhost:8443/actuator/health |

Tarayıcı sertifika uyarısı verir (kendinden imzalı): "Gelişmiş → devam et".

**Demo hesapları** (hepsinin şifresi `DiaMate!2026`):
`patient01@diamate.example` … `patient08@diamate.example` (hasta), `dr.endo@diamate.example`,
`dr.diabetes@diamate.example` (doktor), `caregiver@diamate.example` (bakıcı), `admin@diamate.example` (admin).

## Yemek tanıma

Mobil uygulamada hasta olarak giriş yap → öğün ekle → fotoğraf çek/seç. Uygulama `POST /api/v1/ai/food` çağırır;
backend fotoğrafı konteynerin içindeki Food Vision servisine gönderir, cevabı besin kataloğuyla birleştirir.

Uygulamayı bu konteynere bağlamak (iOS simülatörü):

```bash
docker cp diamate-demo-aio:/data/ssl/ca.crt /tmp/diamate-aio-ca.crt
xcrun simctl keychain booted add-root-cert /tmp/diamate-aio-ca.crt
cd frontend && flutter run --dart-define=API_BASE_URL=https://localhost:8443
```

Uygulama olmadan, terminalden denemek için:

```bash
TOKEN=$(curl -sk https://localhost:8443/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"email":"patient01@diamate.example","password":"DiaMate!2026"}' | python3 -c 'import json,sys;print(json.load(sys.stdin)["accessToken"])')
curl -sk https://localhost:8443/api/v1/ai/food -H "Authorization: Bearer $TOKEN" -F "image=@yemek.jpg;type=image/jpeg"
```

## Yönetim

```bash
docker exec diamate-demo-aio supervisorctl status     # içerideki servisler
docker stop diamate-demo-aio                          # durdur (veri volume'da kalır)
docker start diamate-demo-aio                         # tekrar başlat
docker rm -f diamate-demo-aio && docker volume rm diamate-demo-aio   # tamamen sil (sonraki çalıştırmada veri baştan yüklenir)
```

- Başka bir port: `-p 9443:443 -e HTTPS_PORT=9443` (iki değer aynı olmalı; yönlendirmeler bu portu kullanır).
- Mobil uygulama simülatörde zaten `nginx/ssl/ca.crt`'ye güveniyorsa aynı sertifikayı kullan:
  `-v "$PWD/nginx/ssl:/certs:ro"`.
- Rastgele şifreler (veritabanı, JWT) ilk açılışta üretilir ve volume'daki `/data/secrets.env` dosyasında durur;
  imajda sır yoktur.

## İmajı derlemek

Depo kökünden. Git'te olmayan (ayrıca paylaşılan) üç şey gerekli: model dosyası
`food-vision-service/models/best_resnet50_foodvision.pth`, `Dataset/unified/` ve `Database/data/`. Biri eksikse derleme
başta açık bir mesajla durur.

```bash
docker build -f demo-all-in-one/Dockerfile -t diamate-demo-all-in-one .
```

Başka bir bilgisayara taşımak için: `docker save diamate-demo-all-in-one | gzip > diamate-demo.tar.gz`, orada
`docker load -i diamate-demo.tar.gz` ve yukarıdaki `docker run`.

Compose demosundan farkları: servisler ayrı konteyner yerine aynı konteynerde `127.0.0.1` üzerinde; Flyway
migration'larını ayrı `migrate` konteyneri yerine backend kendisi uygular (yine veritabanı sahibi hesabıyla,
`spring.flyway.user`); uygulama yine yalnız veri yetkisi olan `diamate_app` ile bağlanır.
