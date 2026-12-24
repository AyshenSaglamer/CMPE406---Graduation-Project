# DiaMate Backend

DiaMate, diyabet öz yönetimi ve hasta izleme sistemidir. Bu proje, Flutter mobil uygulamasının (hasta, bakıcı, doktor) konuştuğu **REST API**'dir.

| | |
|---|---|
| Dil / çatı | Java 21, Spring Boot 4.1.3 (Spring MVC, Spring Data JPA / Hibernate 7, Spring Security + JWT, Bean Validation, Actuator) |
| Veritabanı | PostgreSQL 17: takımın ortak veritabanı **Neon** (bulut) ya da yerel Docker (`localhost:5434`); hangisi olduğunu `.env` belirler |
| Build | Maven |
| API | `/api/v1/...`, JSON; hatalar RFC 9457 `application/problem+json` |

## Gereksinimler

- JDK 21 (bu Mac'te: `/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home`)
- Docker Desktop (yalnızca yerel veritabanı için)
- Yan klasörler: `../Database` (şema + veri paketi) ve `../Dataset` (CSV verileri)

## 1. Ortam dosyası

```bash
cp .env.example .env
```

`.env` içinde `POSTGRES_PASSWORD` ve `JWT_SECRET` değerlerini doldurun (`JWT_SECRET` için: `openssl rand -base64 64`). `.env` Git'e **girmez**; hem Docker Compose hem Spring Boot bu dosyayı okur.

- **İlk admin:** Doktor hesaplarını yalnız admin açabilir ve admin açan bir API yoktur. Boş bir kurulumda `DIAMATE_ADMIN_EMAIL` ve `DIAMATE_ADMIN_PASSWORD` doldurulursa backend açılırken, veritabanında hiç `ADMIN` yoksa bu hesabı açar (`FirstAdminSeeder`, denetim kaydı `ADMIN_SEEDED`). Bir admin varken hiçbir şey yapmaz: yeniden başlatma ya da değişkeni değiştirmek şifreyi sıfırlamaz. Değişkenlerden yalnız biri doluysa, şifre kurallara uymuyorsa (en az 8 karakter, yaygın şifre değil, e-postayla aynı değil) ya da e-posta başka bir hesabındaysa backend **açılmaz** ve sebebi loglar. İkisi de boşsa ve admin yoksa yalnızca uyarı loglanır. Şifre koda ya da repoya yazılmaz.

- **Ortak veritabanı (Neon):** `POSTGRES_HOST`, `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD` Neon'dan alınır ve `POSTGRES_SSLMODE=require` yazılır. Ayrıntılar: `../Database/docs/CLOUD_DB.md` (`../Database/tools/set_env_from_neon.sh` `.env`'i otomatik doldurur). `JWT_SECRET` takımda herkeste aynı olmalı.
- **Yerel veritabanı (Docker):** `.env.example`'daki değerler (`localhost`, `5434`, `prefer`). Ortak veriyi bozmadan deneme yapmak için kullanılır.

## 2. Yerel veritabanını başlatma (Docker, isteğe bağlı)

Neon kullanıyorsanız bu adımı atlayın.

```bash
docker compose up -d        # PostgreSQL 17, localhost:5434
docker compose ps           # STATUS: healthy olmalı
```

**İlk kez kuruluyorsa** (veritabanı boşsa) şemayı ve veriyi yükleyin (~1-2 dk):

```bash
set -a; . ./.env; set +a
cd ../Database
PGPORT=$POSTGRES_PORT PGUSER=$POSTGRES_USER PGDATABASE=$POSTGRES_DB PGPASSWORD=$POSTGRES_PASSWORD ./install_mac.sh
cd ../DiaMate
```

Sonuç: `public` şemasında 30 uygulama tablosu, `research` şemasında 14 veri seti tablosu, 12 demo hesap (bkz. `../Database/docs/DEMO_ACCOUNTS.md`).

### Şema değişiklikleri (Flyway)

`Database` paketinin kurduğu şema **sürüm 1** sayılır. Sonraki değişiklikler `src/main/resources/db/migration/V2__...sql`, `V3__...sql` dosyalarıdır; backend açılırken **Flyway** bunları sırayla ve yalnızca bir kez uygular (kayıt: `flyway_schema_history` tablosu).

| Sürüm | Değişiklik |
|---|---|
| V1 | `Database/sql` paketi (başlangıç noktası) |
| V2 | `users`: `full_name` yerine `first_name` + `last_name` (`full_name` artık bunlardan otomatik üretilir), `date_of_birth` ve `gender` eklendi; bu iki bilgi `patient_profiles`'tan `users`'a taşındı |
| V3 | `users.date_of_birth` için V2'de eklenen "1900-01-01'den sonra olmalı" kısıtı (`users_date_of_birth_check`) kaldırıldı |
| V4 | Profili olmayan her `PATIENT` kullanıcısına `patient_profiles` satırı eklendi (`diabetes_type = 'OTHER'`, eşikler varsayılan). Kayıt sırasında bu satır artık otomatik oluşur; tüm hasta kayıt tabloları bu tabloya bağlıdır |
| V5 | Profili olmayan her `CLINICIAN` kullanıcısına `clinician_profiles` satırı eklendi (`specialization = 'General'`). Kayıt sırasında bu satır artık otomatik oluşur; tedavi planı, reçete ve öneri tabloları bu tabloya bağlıdır (2. hafta, 3. gün) |
| V6 | `activity_logs.source` CHECK kuralına `AI_ASSISTANT` eklendi; aktivite de diğer kayıt türleri gibi Dia'dan geldiğini saklar. Kural yalnızca genişledi, mevcut satırlar etkilenmedi (2. hafta, 4. gün) |
| V7 | `alerts.resolved_by` eklendi: uyarıyı kimin çözdüğü (ilk ele alan `acknowledged_by`'da zaten vardı). Boş olabilir; eski uyarılarda değer yok (2. hafta, 5. gün) |
| V8 | `fn_can_access` artık hastanın hesabının da aktif olmasını istiyor: admin bir hasta hesabını durdurunca bakım ekibi o hastanın verisini okuyamaz (önceden care-team listesinden çıkıyordu ama id ile doğrudan okunabiliyordu; 3. hafta, OWASP A01). Yalnız fonksiyon değişti, satır değişmedi |
| V9 | `food_catalog`'a fotoğraf modelinin 24 Türk yemeği eklendi (lahmacun, mantı, simit …): yalnız ad ve görünen ad. Besin değerleri **boş** (`nutrition_source = 'not_available'`), çünkü henüz doğrulanmış bir kaynak yok. Var olan satırlara dokunulmaz (`ON CONFLICT DO NOTHING`) |
| V10 | `food_catalog`'a Food-101'in 101 yemeği, kaba besin tahminleriyle (`Dataset/unified/food_classes.csv` ile aynı değerler, `is_verified = false`). Önceden bu satırları yalnızca research CSV yüklemesi sonrası `08_reference_seed.sql` ekliyordu; tam Docker yığınında ve veritabanı testlerinde bu yükleme yok, bu yüzden `/ai/food` hiçbir yemek için besin değeri döndürmüyordu. Satırları zaten olan veritabanı (yerel kurulum, Neon) değişmez |
| V11 | `auth_sessions` tablosu: girişte açılan oturum (cihaz), refresh token'ın SHA-256'sı ve bir önceki token'ın özeti (tekrar kullanımı yakalamak için), bitiş ve kapanma zamanı/sebebi (`LOGOUT`, `REUSED`, `ACCOUNT_DISABLED`). Access token oturum id'sini (`sid`) taşır ve yalnızca oturum açıkken kabul edilir (24 Kasım, SECURITY.md S-C) |
| V12 | Hesapsız aile üyesi (çocuk): `users.email` ve `password_hash` boş olabilir, ama ikisi birlikte ve yalnızca `PATIENT` için. `care_relationships.manages_patient`: "bu bakıcı bu hastayı yönetiyor" (yalnız `CAREGIVER`, yalnız hesabı olmayan hasta, hasta başına tek yönetici, süresiz). `fn_can_access`: yöneten bakıcı tüm verileri görür ve yeni `write` iznine sahiptir. `auth_sessions`'a şifresiz kullanıcı için oturum yazılamaz: hesapsız kayıtla giriş veritabanı düzeyinde de imkânsız (Nilsu ile, 25 Kasım; planda "V9" idi, V9–V11 dolu olduğu için V12) |
| V13 | `food_catalog`'a `protein_g_per_100g` ve `fat_g_per_100g` kolonları; 125 yemeğin hepsine protein ve yağ, V9'un 24 Türk yemeğine kalori, karbonhidrat ve tipik porsiyon. Hepsi **kaba tahmin** (`is_verified = false`, V10 ile aynı kaynak etiketi). Yağ enerjiden hesaplanır: (kcal − 4 × karbonhidrat − 4 × protein) / 9, böylece dört değer birbiriyle tutarlı. Yalnız boş değerler doldurulur. Ayşenur'un Food Vision'ı; dalında V12 idi, takım `main`'inde V13 oldu. |
| V14 | Klinik takip verileri: `lab_test_types` kataloğu, `lab_results`, `vital_signs`, `screenings`, `clinical_events`, `patient_conditions`, `clinical_notes`, `treatment_plans` genişletmesi, `clinical_write` izni ve klinik özet görünümleri. GP'de V13 olarak yazıldı, 7 Aralık'ta takımın V13'ü yüzünden V14 oldu |
| V15 | V14'ün son inceleme düzeltmeleri (`updated_at` tetikleyicileri ve kısıtlar; eski adıyla V14) |
| V16 | Klinik API desteği: `lab_results` için `client_uuid` ve yumuşak silme, `clinical_notes` için yumuşak silme (eski adıyla V15) |
| V17 | `ai_feedback` (Food Vision sözleşmesi 1.2): hastanın onayladığı ya da düzelttiği her yemek için bir satır: `predicted_food`, `confidence`, `confidence_level`, `is_food`, `food_score`, `corrected_food` (onaylandıysa `predicted_food` ile aynı), `was_correct` (veritabanı hesaplar), `model_version`, `meal_log_id`. Öğünle aynı istekte yazılır (`aiFeedback`). Modeli ölçmek ve yeniden eğitmek için. Fotoğraf ya da EXIF/GPS saklanmaz. Ayşenur'un taslağında V14 idi |
| V18 | `food_photo_usage`: kullanıcının o gün tanımaya gönderdiği yemek fotoğrafı sayısı (günde 5 sınırı için). Kullanıcı başına tek satır, yeni günde baştan başlar. Fotoğraf saklanmaz |
| V20 | `password_reset_codes`: "Forgot password?" kodu. Kullanıcı başına tek satır; kodun yalnız BCrypt hash'i saklanır |

**Klinik migration'lar yeniden numaralandı (7 Aralık 2026):** Takım reposunun `main`'inde V13 yemek migration'ıydı, bu yüzden GP'nin klinik V13–V15'i V14–V16 oldu. Takım reposundaki veritabanları için bir şey yapmak gerekmez (V14–V16 yeni gelir). Eski numaraları uygulamış bir veritabanı (GP'de yerel geliştirme veritabanı) açılışta Flyway doğrulamasında durur. Veri önemli değilse sıfırlayın (Docker'da `docker compose down -v`, sonra yeniden açın). Veri kalacaksa, backend'i açmadan önce sahip hesabıyla geçmiş satırlarını yeni adlara taşıyın, sonra backend'i bir kez `SPRING_FLYWAY_OUT_OF_ORDER=true` ile açın (V13 yemek migration'ı sonradan uygulanır) ve `flyway repair` ile checksum'ları güncelleyin:

```sql
UPDATE flyway_schema_history SET version = '16', script = 'V16__clinical_api_support.sql' WHERE version = '15';
UPDATE flyway_schema_history SET version = '15', script = 'V15__clinical_follow_up_fixes.sql' WHERE version = '14';
UPDATE flyway_schema_history SET version = '14', script = 'V14__clinical_follow_up_data.sql' WHERE version = '13';
```

Uygulanmış bir migration dosyası **değiştirilmez**; yeni bir değişiklik için yeni sürüm dosyası eklenir.

> Backend `.env`'de hangi veritabanı yazıyorsa ona bağlanır ve açılırken eksik migration'ları **o veritabanına** uygular. Ortak Neon veritabanında Flyway herkes için bir kez çalışır; yeni bir migration'ı önce yerel Docker veritabanında deneyin. pgAdmin'deki 5433 ("PostgreSQL 18") kurulumu kullanılmıyor.
> `docker compose down -v` **tüm veriyi siler**; `docker compose stop` ya da `-v` olmadan `docker compose down` veriyi korur.

## 3. Backend'i çalıştırma

- **Eclipse:** `BackendApplication` → *Run As → Java Application*
- **Terminal:**
  ```bash
  export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
  mvn spring-boot:run
  ```

Kontrol: `curl http://localhost:8080/api/v1/health` → `"status":"UP"`, `curl http://localhost:8080/actuator/health` → `"status":"UP"` (veritabanına ulaşılamıyorsa `DOWN`).

### Yapay zekâ servisi (isteğe bağlı)

`/api/v1/ai/parse`, takımın FastAPI servisine (`ai-service`) bağlanır. Adres `.env` içindeki `AI_SERVICE_BASE_URL` değişkeninden okunur (varsayılan `http://localhost:8000`). Servis çalışmıyorsa backend yine açılır; yalnızca bu endpoint **503** döner.

`/api/v1/ai/food` (yemek fotoğrafı) Ayşenur'un `food-vision-service`'ine bağlanır: `FOOD_VISION_BASE_URL` (varsayılan `http://localhost:8001`). Yerelde çalıştırmak için `../food-vision-service/models/best_resnet50_foodvision.pth` gerekir (Git'te yok, Ayşenur'dan alınır):

```bash
cd ../food-vision-service && pip install -r requirements.txt && uvicorn app:app --port 8001
```

## 4. Testler

```bash
mvn test        # birim + web katmanı testleri; Docker açıksa veritabanı testleri de
```

Veritabanı testleri (`src/test/java/.../integration/`) Testcontainers ile Docker'da gerçek bir PostgreSQL 17 açar ve şemayı gerçek kurulumdaki gibi kurar: `../Database/sql` + Flyway V2–V18. Docker çalışmıyorsa bu testler atlanır, diğerleri yine çalışır. GitHub Actions (`.github/workflows/ci.yml`) her push'ta ve PR'da backend, `ai-service` ve Flutter testlerinin hepsini çalıştırır.

`ProtectedRoutesTest` uygulamadaki tüm endpoint'leri Spring'in kendi listesinden bulur ve her birini token'sız çağırır. Yalnızca `register`, `login`, `refresh` ve `health` 401 dışında bir cevap verebilir. Endpoint sayısı değişirse test kırılır: o zaman testteki sayı, aşağıdaki tablo ve `docs/BACKEND_REVIEW.md` birlikte güncellenir.

Postman: `postman/DiaMate.postman_collection.json` dosyasını içe aktarın ve koleksiyonu baştan sona çalıştırın (*Run collection*). Giriş isteği token'ı `accessToken` değişkenine kaydeder. Postman açmadan terminalden çalıştırmak için (backend `localhost:8080`'de açık olmalı):

```bash
npx -y newman@6.2.1 run postman/DiaMate.postman_collection.json
```

Koleksiyon her çalıştırmada yeni test hesapları açar. Ortak Neon verisini kirletmemek için yerel Docker veritabanında çalıştırın.

Sağlamlık taraması ("500 yok" taraması): `tools/api_fuzz_scan.py` her endpoint'in her alanına, sorgu parametresine ve path id'sine sırayla bozuk değerler gönderir (yanlış tip, aşırı büyük sayı, uç tarih, kontrol karakteri, bozuk/çok büyük gövde …). 5xx, `problem+json` olmayan hata ya da 2 saniyeden yavaş cevap bulursa listeler ve 1 ile çıkar. Yalnızca Python standart kütüphanesini kullanır; veri yazdığı için yalnızca `localhost`'a karşı çalışır:

```bash
python3 tools/api_fuzz_scan.py --base http://localhost:8080/api/v1
```

`--accepted` bozuk değerlerden 2xx ile kabul edilenleri de listeler (her biri gerçekten geçerli mi diye elle bakmak için).

`AuthorizationMatrixTest` her endpoint'in hangi rollere açık olduğunu tek bir tabloda tutar ve 4 rolün hepsiyle dener (bkz. [Yetkilendirme](#yetkilendirme-rbac)). Yeni bir endpoint bu tabloya eklenmezse test kırılır.

Veri seviyesindeki izinler (hangi doktor/bakıcı hangi hastanın hangi verisini görür) üç yerde test edilir:

| Test | Ne dener | Nasıl çalışır |
|---|---|---|
| `HealthDataAccessTest` | Her veri türünün hangi izinle paylaşıldığı (ör. insülin → `medications`), izin adlarının veritabanının tanıdığı adlar olması, reddedilen okumanın 404 + denetim kaydı olması, kimsenin hasta adına yazamaması | `mvn test` |
| `../Database/tools/access_rules_test.sql` | `fn_can_access`'in kendisi gerçek veritabanında: 7 izin × hasta, doktor, bakıcı, admin; `PENDING`/`DECLINED`/`REVOKED`, süresi dolmuş ve dolmamış ilişki, pasif üye, değişikliklerin anında etkisi, veritabanı korumaları (58 kontrol; V8'den sonra durdurulmuş hasta da). Her şey tek transaction'da yapılır ve geri alınır | `docker exec -i diamate-postgres psql -U diamate -d diamate < ../Database/tools/access_rules_test.sql` |
| Postman "Permissions (Week 3)" | API üzerinden: hasta doktora tüm izinler kapalı erişim verir, sonra izinleri tek tek açar. Her veri türü yalnızca kendi izniyle açılır; okuma izni yazma izni vermez; izni kapatmak ya da ekipten ayrılmak bir sonraki istekte etkili olur (66 istek) | newman, yukarıdaki gibi |

## 5. Docker imajı

```bash
docker build -t diamate-backend .
```

```bash
docker run --env-file .env -p 8080:8080 diamate-backend
```

İmaj iki aşamada kurulur: Maven ile derleme, sonra yalnızca JRE ile çalıştırma. Uygulama root olmayan `diamate` kullanıcısıyla çalışır ve jar dosyasını değiştiremez. `.env`, `target/`, `Frontend/` ve dokümanlar `.dockerignore` ile imaja girmez; ayarlar yalnızca çalışma anında ortam değişkenleriyle verilir. Container içinden yerel Docker veritabanına bağlanmak için `-e POSTGRES_HOST=host.docker.internal` verilir.

## Endpoint'ler

| Metot | Adres | Erişim | Açıklama |
|---|---|---|---|
| GET | `/api/v1/health` | herkese açık | Uygulama ayakta mı |
| GET | `/actuator/health` | herkese açık | Veritabanı bağlantısı dahil genel durum: `{"status":"UP"}` ya da `DOWN`, yanında yalnızca probe grup adları (`"groups":["liveness","readiness"]`). Bileşen listesi (veritabanı, disk vb.) gösterilmez |
| POST | `/api/v1/auth/register` | herkese açık | `{firstName, lastName, email, password, role, dateOfBirth, gender}` → 201. Rol: `PATIENT` ya da `CAREGIVER`. `CLINICIAN` ve `ADMIN` kayıt olamaz (**400**): doktor hesabını admin açar (`POST /admin/clinicians`). `dateOfBirth` `yyyy-MM-dd`, **en az 16 yaş**. `gender`: `FEMALE`, `MALE`, `OTHER`. Ad/soyad ve şifre kuralları için bkz. [Güvenlik](#güvenlik) |
| POST | `/api/v1/auth/login` | herkese açık | `{email, password}` → `{accessToken, tokenType, expiresIn, refreshToken, refreshExpiresIn, user}`. Her giriş yeni bir oturum (cihaz) açar. Üst üste 5 hatalı şifre → hesap 15 dakika kilitlenir (**429**) |
| POST | `/api/v1/auth/refresh` | herkese açık (refresh token'ın kendisi kimlik) | `{refreshToken}` → login ile aynı cevap: yeni access token **ve yeni refresh token**; gönderilen refresh token artık çalışmaz. Bilinmeyen, süresi dolmuş, logout edilmiş ya da **daha önce kullanılmış** token → **401** (sonuncusunda oturum kapanır ve `REFRESH_TOKEN_REUSED` denetim kaydı yazılır). Pasif hesap → **401** |
| POST | `/api/v1/auth/logout` | giriş yapmış herkes | Token'ın oturumunu kapatır → **204**: access token ve refresh token hemen geçersiz olur, kullanıcının diğer cihazları etkilenmez. Tekrar çağırmak bir şey değiştirmez |
| POST | `/api/v1/auth/password` | giriş yapmış herkes | `{currentPassword, newPassword}` → **204**: kendi şifresini değiştirir. Bu cihazın oturumu açık kalır, diğerleri kapanır. Yanlış mevcut şifre → 400 (`errors.currentPassword`) ve girişteki 5 deneme kilidine sayılır (429); yeni şifre kayıttaki kurallara uyar |
| POST | `/api/v1/auth/password/forgot` | herkese açık | `{email}` → her zaman **204** (e-postanın kayıtlı olup olmadığı belli edilmez). Aktif hasta/bakıcı hesabıysa e-postaya 6 haneli kod gider: 15 dakika geçerli, tek kullanımlık, dakikada 1 ve günde 5 kod. `MAIL_HOST` boşsa **503** |
| POST | `/api/v1/auth/password/reset` | herkese açık (kodun kendisi kimlik) | `{email, code, newPassword}` → **204**: şifre değişir, hesabın bütün oturumları ve varsa giriş kilidi kapanır. Yanlış, süresi dolmuş ya da kullanılmış kod → 400 (`errors.code`); 5 yanlış denemede kod geçersiz olur |
| GET | `/api/v1/users/me` | giriş yapmış herkes | Kendi profili (ad, soyad, e-posta, rol, doğum tarihi, cinsiyet). Kimlik token'dan okunur. |
| POST | `/api/v1/admin/clinicians` | yalnızca `ADMIN` | Doktor hesabı açar: `{firstName, lastName, email, password}` → **201**, cevap `GET /admin/users` satırıyla aynı, `Location: /api/v1/admin/users/{id}`. `password` admin'in doktora verdiği geçici şifredir, şifre kurallarının hepsi geçerli. Hesap aktif açılır, `clinician_profiles` satırı da açılır; doğum tarihi ve cinsiyet boş kalır. E-posta kayıtlıysa **409**. `CLINICIAN_CREATED` olarak denetlenir (yapan admin, hesap `entity_id`) |
| GET | `/api/v1/admin/system` | yalnızca `ADMIN` | Sistem durumu: `users` (toplam, aktif ve her rol için `{role, total, active}`; hesapsız aile üyeleri hasta sayılır), `foods` (`total`, `verified`), `services` (`backend`, `database`, `ai-service`, `food-vision`; her biri `UP`/`DOWN`, cevap verdiyse `responseTimeMs`). Python servislerine `/health` ve `/api/health` ile paralel sorulur, bağlanma 2 sn ve cevap 3 sn sınırıyla: servis kapalıysa sayfa en fazla ~3 sn bekler. Kişisel ya da sağlık verisi yok |
| GET | `/api/v1/admin/foods?q=&verified=&page=&size=` | yalnızca `ADMIN` | Yemek kataloğu, sayfalı, görünen ada göre alfabetik. `q` makine adında (`apple_pie`) ya da görünen adda arar; `verified` `true`/`false`. Her satır: `id, name, displayName, kcalPer100g, carbsGPer100g, defaultServingG, nutritionSource, verified, researchClassId, createdAt` (değerler 100 g başına) |
| POST | `/api/v1/admin/foods` | yalnızca `ADMIN` | Yemek ekler: `{name, displayName, kcalPer100g?, carbsGPer100g?, defaultServingG?, nutritionSource?}` → **201**. `name` fotoğraf modelinin sınıf adıdır: küçük harf, rakam ve `_`, sonradan değişmez; alınmışsa **409**. Sınırlar: kcal 0–900, karbonhidrat 0–100 g, porsiyon 1–5000 g. Kaynak verilmezse `admin`. Yeni yemek **doğrulanmamış** başlar |
| PUT | `/api/v1/admin/foods/{foodId}` | yalnızca `ADMIN` | Düzenlenebilir alanların hepsi gönderilir (`name` hariç). Kalori, karbonhidrat ya da porsiyon değişirse "doğrulandı" düşer; yalnız ad ya da kaynak değişirse kalır |
| PATCH | `/api/v1/admin/foods/{foodId}/verification` | yalnızca `ADMIN` | `{"verified": true}` değerleri doğrulanmış işaretler (fotoğraf tanımada "yaklaşık" etiketi kalkar), `false` geri alır. Kalorisi ya da karbonhidratı olmayan yemek doğrulanamaz (**409**). Değişiklikler `FOOD_CREATED`, `FOOD_UPDATED`, `FOOD_VERIFIED`, `FOOD_UNVERIFIED` olarak denetlenir (değer yazılmaz) |
| GET | `/api/v1/admin/users?q=&role=&active=&page=&size=` | yalnızca `ADMIN` | Hesap listesi, sayfalı (`{items, page, size, totalElements, totalPages}`), en eski hesap önce. Filtrelerin hepsi isteğe bağlı: `q` ad soyadda ya da e-postada geçen metin (büyük/küçük harf fark etmez, `%` ve `_` düz karakterdir, en fazla 100 karakter), `role` (`PATIENT`, `CLINICIAN`, `CAREGIVER`, `ADMIN`; başka değer **400**), `active` (`true`/`false`). `size` 1–200, varsayılan 50. Sağlık verisi, doğum tarihi ve cinsiyet **yok** |
| PATCH | `/api/v1/admin/users/{userId}/status` | yalnızca `ADMIN` | `{"active": false}` hesabı hemen durdurur (giriş 403, mevcut token'lar 401); `{"active": true}` açar, örneğin durdurulmuş bir hesabı geri açar. Admin kendi hesabını değiştiremez (**409**). Her değişiklik denetim kaydına yazılır |
| GET | `/api/v1/admin/audit-logs?userId=&patientId=&action=&success=&from=&to=&page=&size=` | yalnızca `ADMIN` | Denetim kayıtlarında arama, yeniden eskiye (IP ve User-Agent dahil). Filtrelerin hepsi isteğe bağlı; `from`/`to` verilmezse son 14 gün. `action` bir olay adı olmalı (`LOGIN_FAILED` gibi; aksi **400**). Admin'in her araması da `AUDIT_LOG_VIEWED` olarak kaydedilir |
| GET | `/api/v1/care-team/patients` | `CLINICIAN`, `CAREGIVER` | Kullanıcıya **ACTIVE** ilişkiyle erişim vermiş hastalar ve izinleri |
| GET | `/api/v1/care-team/patients/summary?days=14` | `CLINICIAN`, `CAREGIVER` | Web doktor panelinin hasta listesi, tek istekte: son glukoz, son `days` günün (1–90, varsayılan 14) ortalaması ve hedef aralıkta / altında / üstünde geçen süre (%), açık uyarı sayısı. Glukoz alanları `glucose`, `openAlerts` `alerts` izni yoksa `null`. `needsAttention`: açık uyarı ya da TIR < %70, TBR ≥ %4, TAR > %25; bu hastalar önce gelir |
| GET | `/api/v1/care-team/alerts?status=&page=&size=` | `CLINICIAN`, `CAREGIVER` | Uyarı paylaşan **tüm** hastaların uyarıları tek istekte, yeniden eskiye. Her öğede hastanın adı ve uyarı (`alert`). `?status=OPEN&size=1` → `totalElements` açık uyarı sayısıdır |
| POST | `/api/v1/care-team/dependents` | yalnızca `CAREGIVER` | "Aile üyesi ekle": hesabı olmayan biri (ör. çocuk) `{firstName, lastName, dateOfBirth, gender, diabetesType?}` → **201** `{patientId, …, relationshipId}`. Yaş alt sınırı yok; `diabetesType` verilmezse `OTHER`. Bakıcı bu `patientId` ile tüm `/patients/{patientId}/...` kayıtlarını okur **ve yazar**; kişi `GET /care-team/patients`'ta `managed: true` ile görünür. Bu kayıtla kimse giriş yapamaz. Bakıcı başına en fazla 10 kişi (**409**) |
| PUT | `/api/v1/care-team/dependents/{patientId}` | yöneten `CAREGIVER` | Bilgileri düzeltir (tüm alanları gönderin). Başka herkes için **404**. Yöneten bakıcı bu ilişkiden `DELETE /care-relationships/{id}` ile ayrılamaz (**409**) |
| POST | `/api/v1/care-relationships` | yalnızca `PATIENT` | Hasta, doktoru ya da bakıcıyı DiaMate hesabının e-postasıyla davet eder: `{"memberEmail":"dr@example.com"}` ve isteğe bağlı izinler (`canViewGlucose`, `canViewMeals`, `canViewMedications`, `canViewActivity`, `canViewReports`, `canReceiveAlerts`, `canAddRecommendations`). Verilmeyen izinler varsayılandır: hepsi açık, `canAddRecommendations` kapalı (yalnızca doktora verilebilir, bakıcıya → **400**). İsteğe bağlı `expiresAt` (ISO-8601) paylaşımı süreli yapar: o andan sonra üye hiçbir veriyi göremez; gelecekte ve en fazla 2 yıl sonra olmalı (aksi **400** `errors.expiresAt`), verilmezse süresiz. → 201, `PENDING`. Aktif doktor/bakıcı hesabı yoksa (bilinmeyen, hasta ya da kapalı hesap) **404**; aynı kişiye açık davet ya da erişim varsa **409** |
| GET | `/api/v1/care-relationships?status=` | giriş yapmış herkes | Kullanıcının hasta ya da üye olarak taraf olduğu tüm ilişkiler, yeni davetten eskiye. `status`: `PENDING`, `ACTIVE`, `DECLINED`, `REVOKED` (isteğe bağlı). Her ilişkide `hasAccess`: üye hastanın verisini **şu an** görebiliyor mu (`ACTIVE` ve süresi dolmamış). Süresi dolan ilişkinin durumu `ACTIVE` kalır, uygulama `hasAccess`'e bakmalı |
| POST | `/api/v1/care-relationships/{id}/accept` | davet edilen `CLINICIAN` / `CAREGIVER` | `PENDING` → `ACTIVE`; veri paylaşımı bu anda başlar. Zaten `ACTIVE` ise aynen döner; iptal edilmiş/reddedilmiş davet → **409** |
| POST | `/api/v1/care-relationships/{id}/decline` | davet edilen `CLINICIAN` / `CAREGIVER` | `PENDING` → `DECLINED` |
| PATCH | `/api/v1/care-relationships/{id}` | yalnızca ilişkinin hastası | İzinleri ve bitiş tarihini değiştirir; yalnızca gönderilen alanlar değişir (`{"canViewMeals":false}`). `{"expiresAt":"..."}` yeni bitiş tarihi (süresi dolmuş ilişkiyi uzatmak erişimi geri açar), `{"removeExpiry":true}` süreyi kaldırır; ikisi birlikte → **400**. Hemen etkili olur. Kapanmış ilişki → **409**. Süresi dolmuş ama `ACTIVE` bir ilişki varken aynı kişiye yeni davet **409** olur; uzatmak için bu endpoint kullanılır |
| DELETE | `/api/v1/care-relationships/{id}` | ilişkinin iki tarafı | `PENDING`/`ACTIVE` → `REVOKED` (hasta erişimi geri alır ya da daveti iptal eder; üye ayrılır). 204; satır geçmiş olarak kalır. Reddedilmiş davet → **409** |
| GET | `/api/v1/patients/{patientId}/overview` | hastanın kendisi ya da izinli doktor/bakıcı | Hasta özeti (son glukoz, açık uyarılar). Erişim yoksa **404** (hasta yok ile aynı cevap) |
| POST | `/api/v1/patients/{patientId}/glucose-logs` | hasta ya da onu yöneten bakıcı | Glukoz kaydı (mg/dL) → 201 + `Location`. Eşik dışı değer **uyarı** (`alerts`) oluşturur |
| GET | `/api/v1/patients/{patientId}/glucose-logs?from=&to=&page=&size=` | hasta ya da izinli doktor/bakıcı | Yeniden eskiye, sayfalı liste (bkz. aşağıda) |
| GET | `/api/v1/patients/{patientId}/glucose-logs/{logId}` | hasta ya da izinli doktor/bakıcı | Tek kayıt |
| PUT | `/api/v1/patients/{patientId}/glucose-logs/{logId}` | hasta ya da onu yöneten bakıcı | Kaydın tamamını değiştirir |
| DELETE | `/api/v1/patients/{patientId}/glucose-logs/{logId}` | hasta ya da onu yöneten bakıcı | 204, soft delete (`deleted_at`) |
| | `.../insulin-logs`, `.../meal-logs`, `.../activity-logs` | aynı kurallar | İnsülin, öğün ve aktivite için aynı beş endpoint |
| GET | `/api/v1/patients/{patientId}/alerts?status=&from=&to=&page=&size=` | hasta ya da uyarı izni olan doktor/bakıcı | Uyarılar, yeniden eskiye, sayfalı (bkz. [Uyarılar](#uyarılar)) |
| GET | `/api/v1/patients/{patientId}/alerts/{alertId}` | hasta ya da uyarı izni olan doktor/bakıcı | Tek uyarı |
| PATCH | `/api/v1/patients/{patientId}/alerts/{alertId}` | hasta ya da uyarı izni olan doktor/bakıcı | `{"status":"ACKNOWLEDGED"}` ya da `{"status":"RESOLVED"}` |
| GET | `/api/v1/patients/{patientId}/recommendations` | hasta ya da bakım ekibindeki (ACTIVE) doktor | Doktor notları, en yeni önce, sayfalı. `readAt`: hastanın ilk açtığı an (`null` = okunmadı) |
| POST | `/api/v1/patients/{patientId}/recommendations` | yalnızca `CLINICIAN`, hastanın bakım ekibinde | `{"message":"..."}` (en fazla 2000 karakter) → **201**. Ayrıca izin gerekmez: not doktorun hastaya mesajıdır, hastanın verisi değil; hasta doktoru zaten kendisi davet etti. Mevcut `recommendations` tablosu (migration yok) |
| POST | `/api/v1/patients/{patientId}/recommendations/{id}/read` | yalnızca `PATIENT`, kendi notu | Notu okundu işaretler (ilk seferki zaman korunur) |
| GET | `/api/v1/patients/{patientId}/reminders` | hasta ya da `medications` izni olan doktor/bakıcı | Hatırlatıcılar (ilaç, glukoz ölçümü, öğün, randevu), günün saatine göre sıralı. Sayfasız (hasta başına en fazla 50) |
| POST | `/api/v1/patients/{patientId}/reminders` | hasta ya da onu yöneten bakıcı | `{reminderType?, medicationName, dosage?, message?, scheduledTime, daysOfWeek, timezone?, active?}` → 201 + `Location`. `scheduledTime` `"08:00"` (`timezone`'daki yerel saat), `daysOfWeek` `["MONDAY","FRIDAY"]`, `timezone` IANA adı ya da `"+03:00"` (varsayılan `UTC`). `reminderType` varsayılan `MEDICATION`; o zaman `medicationName` zorunlu (**400** `errors.medicationName`). 50 hatırlatıcıdan sonra **409**. Bildirimi telefon kendisi kurar; backend tanımı ve cevapları saklar |
| GET | `/api/v1/patients/{patientId}/reminders/{reminderId}` | hasta ya da `medications` izni olan doktor/bakıcı | Tek hatırlatıcı; `missedCount` ve `lastTriggeredAt` dahil |
| PUT | `/api/v1/patients/{patientId}/reminders/{reminderId}` | hasta ya da onu yöneten bakıcı | Hatırlatıcının tamamını değiştirir; `active:false` silmeden durdurur |
| DELETE | `/api/v1/patients/{patientId}/reminders/{reminderId}` | hasta ya da onu yöneten bakıcı | 204; hatırlatıcının geçmiş cevapları da silinir (`ON DELETE CASCADE`) |
| POST | `/api/v1/patients/{patientId}/reminders/{reminderId}/events` | hasta ya da onu yöneten bakıcı | Bir hatırlatma anına hastanın cevabı: `{"scheduledFor":"2026-11-23T05:00:00Z","status":"TAKEN"}`; `status` `TAKEN`, `SKIPPED` ya da `MISSED` (diğerleri **400**). Yeni an → 201; aynı `scheduledFor` tekrar gelirse durumu değişir → 200 (ör. önce `MISSED`, sonra geç alındı `TAKEN`). `MISSED` her an için bir kez `missedCount`'a sayılır. En fazla 1 gün ilerisi kabul edilir. `v_reminder_adherence_30d` bu satırları sayar *(Nilsu)* |
| GET | `/api/v1/patients/{patientId}/reminder-events?from=&to=&page=&size=` | hasta ya da `medications` izni olan doktor/bakıcı | Tüm hatırlatıcıların cevapları, yeniden eskiye, sayfalı; varsayılan son 14 gün (ilaç uyumu geçmişi) |
| POST | `/api/v1/ai/parse` | `PATIENT`, `CAREGIVER` | `{text}` → yapay zekâ servisinin anladığı kayıtlar. **Hiçbir şey kaydetmez** (bkz. aşağıda) |
| POST | `/api/v1/ai/food` | `PATIENT`, `CAREGIVER` | `multipart/form-data`, alan `image`: JPG, PNG ya da WEBP yemek fotoğrafı, en fazla **5 MB** ve 50 megapiksel. Modelin en iyi 3 tahminini yaklaşık besin değerleriyle döner: `{model, lowConfidence, requiresConfirmation, predictions: [{food, displayName, confidence, foodCatalogId, kcalPer100g, carbsGPer100g, typicalServingG, carbsGPerServing, nutritionVerified}], note}`. **Hiçbir şey kaydetmez, fotoğrafı saklamaz.** Hatalı dosya ya da 5 MB'tan büyük fotoğraf → 400 `errors.image`; istek 6 MB'ı geçerse okunmadan → 413; servisin kullanamadığı görüntü → 422, servis kapalı → 503. Kullanıcı başına günde **5** fotoğraf; 6. → 429 + `Retry-After` |
| POST | `/api/v1/ai/voice` | `PATIENT`, `CAREGIVER` | `multipart/form-data`, alan `audio`: WAV, MP3, M4A, WEBM ya da OGG, en fazla **10 MB**. Konuşmayı metne çevirir (Whisper) ve `/ai/parse` gibi anlar: `{status, transcript, resultCount, results, message}`. **Hiçbir şey kaydetmez**; kayıt yine `ai-entries` ile. Hatalı dosya → 400 `errors.audio`, 10 MB'tan büyük → 413, JSON gövde → 415, anlaşılmayan konuşma → 422 |
| GET | `/api/v1/ai/patients/{patientId}/summary` | hasta + `reports` ve `glucose` izni olan doktor/bakıcı | Yapay zekâ özeti (istatistik, örüntüler, içgörüler; Ayşen). `from`/`to` (varsayılan son 14 gün, en fazla 31 gün), `rangeLow`/`rangeHigh` (varsayılan 70/180, 10–600). Öğün ve aktivite yalnızca izin varsa eklenir; karbonhidratı bilinmeyen öğün ve süresi bilinmeyen aktivite `null` ile gönderilir (servis sıfır saymaz). 2'den az glukoz → 400, servisin işleyemediği istek → 422 (servisin açıklamasıyla), servis hatası → 502/503 |
| GET | `/api/v1/ai/patients/{patientId}/anomaly`, `/data-quality`, `/drift`, `/prediction` | özetle aynı | Ayşen'in hasta geçmişi analizleri, özetle aynı parametre ve kurallarla: **anomaly** (hastanın kendi örüntüsüne göre olağan dışı değerler; en az 7 okuma), **data-quality** (eksik değer, tekrar, geçersiz zaman, uzun boşluk), **drift** (yeni verinin eski döneme göre değişimi, model izleme; en az 10 kayıt), **prediction** (deneysel XGBoost glukoz eğilimi, olasılık ve açıklama). Cevap yapay zekâ servisinin JSON'u, değiştirilmeden. Teşhis ya da tedavi önerisi değildir. Az veri → 422, model yüklü değil → 503 |
| GET | `/api/v1/ai/patients/{patientId}/nutrition?periodDays=7`, `/nutrition/comparison?periodDays=7`, `/nutrition/weekly`, `/nutrition/patterns?periodDays=7` | hasta veya **meals** izni olan ekip üyesi | Ayşen'in Smart Food Memory analizleri (öğün kayıtlarından, `periodDays` 3 ya da 7): **nutrition** 3/7 günlük kalori, karbonhidrat, protein, yağ toplamları ve günlük ortalamalar (`from`/`to` isteğe bağlı, varsayılan son `periodDays` gün); **comparison** "What changed?": son `periodDays` gün ile ondan önceki `periodDays` gün; **weekly** son 7 günün haftalık özeti; **patterns** öğünsüz günler, benzer karbonhidrat günleri, değişkenlik. Cevap yapay zekâ servisinin JSON'u, değiştirilmeden; tanımlayıcıdır, teşhis ya da tedavi önerisi değildir. Dönemde öğün yok → 400 |
| GET | `/api/v1/ai/patients/{patientId}/meals/{mealId}/response` | hasta veya **meals** + **glucose** izni olan ekip üyesi | Bir öğün etrafında gözlenen glukoz değişimi: öğünden en fazla 60 dk önceki ve yaklaşık 2 saat (120 ± 30 dk) sonraki ölçüm. Ölçüm eksikse `status: NOT_ENOUGH_DATA` (200). Nedensellik ya da tahmin değildir. Başka hastanın öğünü → 404 |
| GET | `/api/v1/patients/{patientId}/access-log?from=&to=&page=&size=` | yalnızca hastanın kendisi | Hastanın verisini **başka kimin** okuduğu ya da değiştirdiği (reddedilen denemeler dahil), yeniden eskiye: kim (ad, rol), ne (`action`, `dataType`), sonuç (`success`). Varsayılan son 14 gün. Karşı tarafın IP'si gösterilmez. Doktor/bakıcı/admin **403**, başka hasta **404** |
| POST | `/api/v1/patients/{patientId}/ai-entries` | hasta ya da onu yöneten bakıcı | Hastanın (ya da yöneten bakıcının) onayladığı `/ai/parse` kayıtlarını `AI_ASSISTANT` kaynağıyla kaydeder → 201 (hepsi daha önce kaydedilmişse 200). Hepsi ya da hiçbiri (bkz. [Yapay zekâ asistanı](#yapay-zekâ-asistanı)) |
| GET | `/api/v1/lab-test-types` | giriş yapmış herkes | Tahlil türü kataloğu (kod, ad, birim, hedef aralık) |
| | `/api/v1/patients/{patientId}/lab-results`, `.../vital-signs`, `.../screenings`, `.../clinical-events`, `.../conditions`, `.../clinical-notes` | okuma: `reports` izni; yazma: `clinical_write` | Klinik kayıtlar, her biri `POST`, `GET` liste, `GET /{id}`, `PUT /{id}`, `DELETE /{id}` (6 × 5 = 30 endpoint). Listeler sayfalıdır; `from`/`to` verilmezse **son 365 gün**. Okuyan hasta/doktor/bakıcı `reports` izni ister, yoksa **404**. Yazma: hasta, yöneten bakıcı ya da `reports` izinli doktor; başkası **404**. Değiştirme ve silme yalnızca kaydı giren kişiye açıktır (**403** `Only the person who entered this record can change it`); hasta, yazarın erişimi bittiyse kaydı yine silebilir. `source` sunucuda belirlenir (`MANUAL` hasta/bakıcı, `CLINICIAN` doktor; `vital-signs`'ta ayrıca `DEVICE`). Notlarda `source` yoktur, yazar `enteredBy`'dır |
| | `/api/v1/patients/{patientId}/lab-documents` | okuma: `reports` izni; yazma: `clinical_write` | Tahlil belgeleri (PDF, JPG ya da PNG, en çok 10 MB): `POST` (multipart, alan `file`, isteğe bağlı `takenAt`) → 201; `GET` liste (dosya baytları olmadan, en yeni önce); `GET /{id}/file` dosyanın kendisi (her zaman indirme olarak, `Cache-Control: no-store`); `DELETE /{id}` kalıcı siler (yalnız yükleyen; hasta, yükleyenin erişimi bittiyse yine silebilir). Tür, dosya adından değil ilk baytlarından belirlenir. Uygulama değerleri telefonda okuyup `lab-results` ile kaydeder |
| GET | `/api/v1/patients/{patientId}/glucose-metrics` | `reports` **ve** `glucose` izni | Son 14 gün: ortalama, GMI, CV, aralıkta/altında/üstünde yüzdeler. Okuma yoksa 200 ve `readings = 0`. Değerler glukoz okumalarından hesaplandığı için yalnız `reports` izni yetmez: `glucose` izni olmayan doktor/bakıcı **404** alır (`clinical-summary` ve `latest-labs` yine 200; yapay zekâ özetiyle aynı kural) |
| GET | `/api/v1/patients/{patientId}/latest-labs` | `reports` izni | Her tahlil türünün en yeni sonucu, hedef dışı mı |
| GET | `/api/v1/patients/{patientId}/clinical-summary` | `reports` izni | BMI, gecikmiş taramalar, aktif durumlar, son tansiyon, sonraki vizit |
| GET | `/api/v1/patients/{patientId}/treatment-plan` | `reports` izni | Aktif tedavi planı; yoksa **404** `No active plan` |
| PUT | `/api/v1/patients/{patientId}/treatment-plan` | yalnızca `CLINICIAN` (`reports` izinli) | Aktif planı kapatıp bugünden başlayan yenisini açar → 200 |

Diğer tüm adresler `Authorization: Bearer <accessToken>` ister.

### Yetkilendirme (RBAC)

- **Rol seviyesi:** Token'daki `role` alanı Spring Security'de `ROLE_<rol>` yetkisine çevrilir; endpoint'lerde `@PreAuthorize("hasRole('ADMIN')")` gibi kurallar vardır.
- **Veri seviyesi:** Bir hastanın verisine kimin erişebileceğine veritabanındaki `fn_can_access` fonksiyonu karar verir: hastanın kendisi ya da **ACTIVE**, süresi dolmamış ve ilgili izni olan bakım ilişkisi; üyenin **ve** hastanın hesabı aktif olmalı (V8). `ADMIN` sağlık verisine erişemez.
- **Hata cevapları:** Token yok veya geçersiz → **401**, rol uymuyor → **403**, veri erişimi yok → **404**; hepsi `application/problem+json`.
- **Yetki matrisi** (rol seviyesi; veri seviyesi her satırda ayrıca `fn_can_access`):

| Endpoint'ler | PATIENT | CLINICIAN | CAREGIVER | ADMIN |
|---|---|---|---|---|
| `register`, `login`, `refresh`, `health` (herkese açık), `logout` (giriş yapmış herkes) | ✓ | ✓ | ✓ | ✓ |
| `GET /users/me`, `GET /patients/{id}/overview`, kayıtların `GET`'leri, `GET`/`PATCH …/alerts`, `GET …/reminders` ve `…/reminder-events`, `GET /ai/patients/{id}/summary` | ✓ | ✓ | ✓ | ✓ (veri yok → 404) |
| Kayıtların `POST`/`PUT`/`DELETE`'i (klinik kayıtlar hariç, aşağıdaki satır), hatırlatıcıların `POST`/`PUT`/`DELETE`'i ve `POST …/reminders/{id}/events`, `POST /ai/parse`, `POST /ai/voice`, `POST /ai/food`, `POST …/ai-entries` | ✓ | 403 | ✓ (yalnız yönettiği hesapsız aile üyesi; `HealthDataAccess.checkCanWrite`, başka hasta → 404) | 403 |
| Klinik kayıtlar (`lab-results`, `vital-signs`, `screenings`, `clinical-events`, `conditions`, `clinical-notes`, `treatment-plan`, `glucose-metrics`, `latest-labs`, `clinical-summary`): okuma `reports` izni ister (`glucose-metrics` ayrıca `glucose`). Yazma: PATIENT, yöneten CAREGIVER ya da `reports` izinli CLINICIAN (`clinical_write`; veri erişimi yoksa 404). `clinical-notes` `POST`/`PUT` ve `treatment-plan` `PUT` yalnızca CLINICIAN; `clinical-notes` `DELETE` ayrıca PATIENT'a açıktır | ✓ (not `POST`/`PUT` ve plan `PUT` → 403; not `DELETE` ✓) | ✓ (`reports` izniyle okur ve yazar; izin yoksa 404) | ✓ (okur; yalnız yönettiği hastaya yazar, başka hasta → 404; not ve plan yazma, not `DELETE` → 403) | 403 |
| `GET /care-team/patients`, `GET /care-team/patients/summary`, `GET /care-team/alerts`, `POST /care-relationships/{id}/accept` ve `/decline` | 403 | ✓ | ✓ | 403 |
| `POST /care-relationships` (davet), `PATCH /care-relationships/{id}` (izinler) | ✓ | 403 | 403 | 403 |
| `GET /care-relationships`, `DELETE /care-relationships/{id}` | ✓ | ✓ | ✓ | ✓ (taraf değilse 404 / boş liste) |
| `POST /admin/clinicians`, `GET /admin/users`, `PATCH /admin/users/{id}/status`, `GET /admin/audit-logs`, `GET /admin/system`, `/admin/foods` (4 uç nokta) | 403 | 403 | 403 | ✓ |
| `GET /patients/{id}/access-log` | ✓ (yalnız kendisi, başkası 404) | 403 | 403 | 403 |

### Hata cevapları

Her hata aynı biçimde döner (RFC 9457, `Content-Type: application/problem+json`):

```json
{"type": "about:blank", "title": "Validation failed", "status": 400, "detail": "One or more fields are invalid",
 "instance": "/api/v1/patients/5/glucose-logs", "errors": {"glucoseValue": "Must be a whole number"}}
```

| Durum | Ne zaman | Gövde |
|---|---|---|
| 400 | Alan kuralı (`@Valid`), yanlış tip, bilinmeyen enum değeri, hatalı tarih, URL'de yanlış tip, metinde kontrol karakteri | `errors: {alan: mesaj}`. Örnek: `"mealContext": "Must be one of: FASTING, BEFORE_MEAL, ..."`, `"dateOfBirth": "Must be a date in yyyy-MM-dd format"`, `"patientId": "Must be a whole number"`, `"notes": "Must not contain control characters"` |
| 405 | Desteklenmeyen HTTP metodu (herkese açık adreslerde de) | `detail` |
| 400 | Gövde JSON değil / gövde yok / nesne yerine dizi | `detail`: `Request body is not valid JSON` / `Request body is required` / `Request body must be a JSON object` |
| 401 | Token yok, geçersiz, süresi dolmuş, **oturumu kapanmış (logout) ya da hesap pasif veya silinmiş**; refresh token geçersiz | `detail`: `Authentication required` / `Invalid or expired access token` |
| 403 | Rol uygun değil; doğru şifreyle giriş ama hesap admin tarafından durdurulmuş | `detail` |
| 400 | Adres Spring Security'nin güvenlik duvarına takıldı (ör. `;`, `..` ya da `%3B` içeren path) | `detail`: `The request is not valid` (6. gün; önceden Spring Boot'un `timestamp`/`error`/`path` gövdesi). `%00` ve `%2F` içeren adresleri Tomcat, Spring'e gelmeden kısa bir HTML sayfasıyla reddeder |
| 404 | Kayıt yok, erişim yok (ikisi ayırt edilmez), bilinmeyen adres | `detail`: örn. `Patient not found`, `Resource not found` |
| 409 | E-posta zaten kayıtlı; `clientUuid` silinmiş bir kayda ait; çözülmüş/kapatılmış bir uyarının durumu değiştirilmek istendi; admin kendi hesabının durumunu değiştirmek istedi | `detail` |
| 413 | İstek gövdesi 1 MB'tan büyük | `detail`: `Request body must be at most 1 MB` |
| 429 | Hesap kilitli (çok fazla hatalı giriş) | `detail` + `Retry-After: <saniye>` başlığı |
| 500 | Beklenmeyen hata | `detail`: `An unexpected error occurred`. Ayrıntı yalnızca sunucu log'una yazılır |
| 502 / 503 | Yapay zekâ servisi hata döndü / ulaşılamıyor | `detail` |

Tam sayı alanlarına ondalık değer (`"glucoseValue": 120.7`) gönderilirse **400** döner; değer sessizce `120`'ye kesilmez.

Yanlış JSON tipindeki değer de **400** döner, başka bir değere çevrilmez (3. hafta):

| Gönderilen | Önceden | Şimdi (`errors.<alan>`) |
|---|---|---|
| `"active": 0`, `"canViewMeals": -1` | `false` / `true` sayılıyordu (`{"active":0}` hesabı durduruyordu) | `Must be true or false` |
| `"source": 0`, `"intent": 0` | enum'un ilk değeri (`MANUAL`, `LOG_GLUCOSE`) | `Must be one of: ...` |
| `"measurementTime": 0` | 1970'ten beri saniye: kayıt 1970-01-01 tarihine yazılıyordu | `Must be an ISO-8601 date-time, e.g. 2026-10-05T08:30:00Z` |
| `"notes": 42`, `"notes": true` | `"42"`, `"true"` metni | `Must be text` |
| `"glucoseValue": "120"` | `120` | `Must be a whole number` |
| `"carbsG": ""`, `"canViewMeals": " "`, `"clientUuid": ""` | `null` (izinde: "değiştirme") | alanın tipine göre mesaj |
| `?from=0` (query) | 1970'ten beri milisaniye | `errors.from` |

`null` hâlâ "gönderilmedi" demektir. Enum'lar adıyla, zamanlar ISO-8601 metniyle gönderilir (`+03:00` gibi bir saat farkı olabilir; URL'de `%2B03:00`).

### Sağlık kayıtları (glukoz, insülin, öğün, aktivite)

| Kayıt | Zaman alanı | Doktor/bakıcının görmesi için izin |
|---|---|---|
| Glukoz | `measurementTime` | `can_view_glucose` |
| İnsülin | `administeredAt` | `can_view_medications` (ayrı bir insülin izni yok) |
| Öğün | `eatenAt` | `can_view_meals` |
| Aktivite | `startedAt` | `can_view_activity` |

- **Yazma (glukoz, insülin, öğün, aktivite):** hastanın kendisi ya da onu **yöneten bakıcı** (hesapsız aile üyesi, V12; `fn_can_access(..., 'write')`). Doktor ve admin **403**; görme izni olan ama yönetmeyen bakıcı ve başka bir hasta **404** alır. Kural tek bir yerde (`HealthDataAccess.checkCanWrite`) tutulur. Hatırlatıcılar ve yapay zekâ girişleri şimdilik yalnızca hastanın kendisi içindir.
- **Zamanlar:** ISO-8601, örneğin `2026-10-05T08:30:00Z`. Gelecek zaman kabul edilmez (telefon saati için 5 dakika tolerans var); 1900'den önceki zaman da kabul edilmez (`Time must not be before the year 1900`). Listelerin `from`/`to`'su 1900–9999 arasında olmalı (`Must be between the years 1900 and 9999`). Önceden veritabanının saklayamadığı bir yıl (ör. `-1000000000`) **500** veriyordu (6. gün). URL içinde `+03:00` yazılacaksa `+` işareti `%2B` olarak gönderilir.
- **Liste:** `from` ve `to` verilmezse **son 14 gün** listelenir. `size` varsayılanı 50, en fazla 200. Cevap: `{items, page, size, totalElements, totalPages}`.
- **`clientUuid` (isteğe bağlı):** Uygulama her kayıt için bir UUID üretir. Aynı UUID ikinci kez gelirse yeni kayıt açılmaz, mevcut kayıt **200** ile döner. Bu, iki istek **aynı anda** gelse de geçerlidir: ikinci istek, aynı `clientUuid` için alınan PostgreSQL advisory lock'unda ilkinin bitmesini bekler ve onun kaydını döner (6. gün; önceden ikincisi 409 alıyordu). UUID silinmiş bir kayda aitse **409** döner (`This clientUuid belongs to a deleted log; send the entry with a new clientUuid`).
- **`source`:** `MANUAL` (varsayılan) ya da `AI_ASSISTANT`, dört türde de. Aktivite V6'dan önce yalnızca `MANUAL` olabiliyordu. Öğün ayrıca `AI_PHOTO` olabilir (fotoğraftan tanınan yemek); diğer türlerde `AI_PHOTO` → 400. `PUT` kaynağı değiştirmez: bir kaydın nereden geldiği sonradan değişmez.
- **`aiConfidence` (yalnız öğün):** Fotoğraf modelinin hastanın onayladığı yemek için verdiği güven, 0–1, en fazla 3 ondalık (`/ai/food` cevabındaki `confidence`). İsteğe bağlı, yalnız `source: AI_PHOTO` ile gönderilebilir; başka kaynakla → 400 `errors.aiConfidence`. Cevapta döner, `PUT` değiştirmez.
- **`aiFeedback` (yalnız öğün, yalnız `POST`):** Fotoğraftan sonra hastanın onayladığı ya da düzelttiği yemekler, en fazla 10: `[{"predictedFood": "pizza", "confidence": 0.41, "confidenceLevel": "LOW", "isFood": true, "foodScore": 0.97, "correctedFood": "lahmacun", "modelVersion": "resnet50-3bc8900d"}]`. `predictedFood` modelin en iyi tahmini, `correctedFood` hastanın seçtiği ya da yazdığı yemek (onayladıysa aynısı). Değerler `/ai/food` cevabından kopyalanır; `confidenceLevel` yoksa `confidence`'tan, `isFood` yoksa `true`. Öğünle aynı işlemde `ai_feedback`'e yazılır, cevapta dönmez; aynı `clientUuid` tekrar gelirse yazılmaz. Her kaynakla gönderilebilir: tahmini seçmeyip yemeği yazan hasta `MANUAL` öğün kaydeder ve en değerli düzeltme budur.
- **Doğrulama:** Sınırlar veritabanındaki CHECK kurallarıyla aynı. Örneğin glukoz 10–600 mg/dL, insülin 0'dan büyük ve en fazla 300 ünite (en fazla 2 ondalık). Hatalı alanlar **400** + `errors: {alan: mesaj}` döner.
- **Öğün silme:** Bir öğün silinince ona bağlı insülin dozlarının `mealLogId`'si `null` olur (aynı transaction'da). Veritabanındaki `ON DELETE SET NULL` yalnızca gerçek silmede çalıştığı için bu iş backend'de yapılır. Silinmiş bir öğüne yeniden bağlamaya çalışmak **400** (`errors.mealLogId`) döner.
- **Uyarı:** Yeni glukoz değeri hastanın eşiklerinin dışındaysa (`fn_glucose_alert_type`) `alerts` tablosuna kayıt eklenir: `URGENT_LOW`/`URGENT_HIGH` → `CRITICAL`, `LOW`/`HIGH` → `WARNING`. Ölçüm silinirse ya da değeri düzeltilirse o ölçümün **açık** (`OPEN`) uyarısı `DISMISSED` olur; düzeltilen değer yeniden kontrol edilir (hâlâ eşik dışındaysa yeni uyarı açılır). Böylece yanlış girilmiş bir değer bakım ekibine sahte bir uyarı olarak kalmaz. `ACKNOWLEDGED`/`RESOLVED` uyarılara dokunulmaz.

### Uyarılar

- **Kim görür:** Hastanın kendisi ya da `can_receive_alerts` izni olan **ACTIVE** bakım ilişkisi (`fn_can_access(..., 'alerts')`). Erişim yoksa **404**; doktor/bakıcının her okuması denetim kaydına yazılır.
- **Liste:** `status` (`OPEN`, `ACKNOWLEDGED`, `RESOLVED`, `DISMISSED`), `from`, `to` isteğe bağlı. Kayıt listelerinden farklı olarak **varsayılan 14 gün sınırı yok**: açık bir uyarı biri ilgilenene kadar listede kalır (overview'daki `openAlerts` sayısıyla aynı). `size` varsayılanı 50, en fazla 200.
- **Durum akışı:** `OPEN` → `ACKNOWLEDGED` → `RESOLVED` (ya da doğrudan `OPEN` → `RESOLVED`). İlk ilgilenen kişi ve zaman `acknowledgedBy`/`acknowledgedAt`'e, çözülme zamanı `resolvedAt`'e yazılır. `DISMISSED` yalnızca backend tarafından verilir (ölçüm silindi/düzeltildi).
- **Hatalar:** `OPEN`/`DISMISSED` istemek → **400**; zaten olan durumu istemek → değişmeden **200** (uygulamanın tekrar denemesi hata sayılmaz); `RESOLVED` ya da `DISMISSED` bir uyarıyı değiştirmek → **409**.
- **Kim değiştirir:** Görenlerle aynı kişiler: hasta ve `alerts` izinli doktor/bakıcı (karar: 12 Ekim 2026). Sağlık kayıtlarını yine yalnızca hasta yazar.
- **Aynı anda değişiklik (5. gün):** Durum tek bir koşullu `UPDATE` ile değişir (`OPEN` → `ACKNOWLEDGED`; `OPEN`/`ACKNOWLEDGED` → `RESOLVED`). İki kişi aynı anda onaylarsa **ilk onaylayan** kaydedilir, ikisi de 200 alır ve aynı sonucu görür. Backend'in araya girip `DISMISSED` yaptığı (ölçüm silindi) bir uyarı yeniden açılmaz, **409** döner.
- **Kim çözdü (V7):** `resolvedBy` ve `resolvedAt`. Doğrudan çözülen uyarıda ilk ele alan da aynı kişi olarak yazılır.
- **Denetim kaydı:** Her durum değişikliği `ALERT_STATUS_CHANGED` olarak yazılır: kim, hangi hasta, hangi uyarı (`entity_id`), eski ve yeni durum (`details`).
- **Bakım ekibi listesi:** `GET /care-team/alerts`, hasta başına ayrı istek yerine tüm hastaların uyarılarını tek istekte verir. Denetim kaydı yalnızca dönen sayfadaki hastalar için yazılır.
- Flutter'daki doktor ve bakıcı uyarı ekranı bu API'yi kullanır (`DiaMate/Frontend/lib/data/alert_store.dart`).

### Yapay zekâ asistanı

İki adımdır ve FastAPI'nin cevabı **hasta onaylamadan hiçbir zaman kaydedilmez**:

1. `POST /api/v1/ai/parse` (yazı) ya da `POST /api/v1/ai/voice` (ses kaydı; cevapta Whisper'ın duyduğu `transcript` de var): Dia'nın anladıklarını gösterir, hiçbir şey kaydetmez.
2. `POST /api/v1/patients/{patientId}/ai-entries`: Hastanın onayladığı (gerekirse düzelttiği) kayıtları kaydeder.

**1. adım:** Akış Flutter → backend → FastAPI şeklindedir. Backend, `{text}` alanını servisin `/api/v1/nlp/parse-multiple` endpoint'ine iletir ve şu cevabı döner: `{status, resultCount, results: [{intent, status, value, unit, activity, message}], message}`. `intent` alanı `LOG_GLUCOSE`, `LOG_INSULIN`, `LOG_MEAL` ya da `LOG_ACTIVITY` olabilir. Üst düzey `status` hiçbir şey anlaşılmadıysa `UNKNOWN` olur; o zaman sebebi üst düzey `message` alanında yazar.

Backend bu sonucu **kaydetmez**. Servis çalışmıyorsa cevap **503**, servis hata döndürürse **502** olur. Servis yeniden açılınca backend'i yeniden başlatmak gerekmez.

**2. adım:** Uygulama, hastanın onayladığı `SUCCESS` kayıtlarını aynen gönderir; her kayda bir `clientUuid` eklenir:

```json
{"entries": [
  {"intent": "LOG_GLUCOSE", "value": 125.0, "unit": "mg/dL", "clientUuid": "..."},
  {"intent": "LOG_ACTIVITY", "value": 30.0, "unit": "minutes", "activity": "walked", "clientUuid": "..."}]}
```

İsteğe bağlı alanlar: `at` (zaman; verilmezse şimdi), `mealType` (öğün; verilmezse `OTHER`), `mealContext` (glukoz). Backend her kaydı ilgili kayıt türüne çevirir:

| `intent` | Kayıt | Kural |
|---|---|---|
| `LOG_GLUCOSE` | glukoz | Birim `mg/dL` (ya da boş). Dia `125.0` döndürür; tam sayı olarak kaydedilir. `125.5` → 400 (yuvarlanmaz) |
| `LOG_INSULIN` | insülin | Birim `units` (ya da boş). Tip ve uygulama şekli `OTHER` |
| `LOG_MEAL` | öğün | Birim `grams` (ya da boş) → `carbsG`. `mealType` verilmezse `OTHER` |
| `LOG_ACTIVITY` | aktivite | `activity` (ör. `walked`) zorunlu. `minutes` olduğu gibi, `hours` × 60, `seconds` ÷ 60 → `durationMinutes`. `km`, `miles`, `meters`, `repetitions` için süre tahmin edilmez: miktar notlara yazılır (`"5 km"`). Birim yoksa ya da `unspecified` ise (ör. "I walked 30") → 400; uygulama hastaya birimi sormalı |

- **Kurallar:** Kayıt endpoint'lerinin kuralları aynen uygulanır (glukoz 10–600, insülin ≤ 300, gelecek zaman yok, düşük/yüksek glukoz uyarısı). Hatalı kayıt **400** alır ve hata o kaydın adıyla döner, ör. `errors: {"entries[1].value": "Dose must be at most 300 units"}`.
- **Hepsi ya da hiçbiri:** Tek bir kayıt hatalıysa hiçbiri kaydedilmez.
- **Sınırlar ve tekrar gönderim:** En fazla 10 kayıt. Aynı `clientUuid` ile tekrar gönderilen kayıt yeniden kaydedilmez (`created: false`).
- **Yetki:** Yalnızca hasta kaydeder. Doktor, bakıcı ve admin **403**; başka hastanın id'si **404**.
- **AI'ya bağımlı değil:** Bu adım yapay zekâ servisine ihtiyaç duymaz, servis kapalıyken de çalışır.
- **Cevap:** `{savedCount, saved: [{intent, id, created, log}]}`. `log`, ilgili kayıt endpoint'inin cevabıyla aynı biçimdedir.

**Docker:** Docker Compose içinde backend'e `AI_SERVICE_BASE_URL=http://ai-service:8000` verilir; yerelde varsayılan `http://localhost:8000`'dir.

### Yemek fotoğrafı (Food Vision)

`POST /api/v1/ai/food` fotoğraftaki yemeği, tabakta birden fazla yemek varsa her birini tahmin eder (Ayşenur'un ResNet50 modeli: Food-101'in 101 sınıfı + 24 Türk yemeği, test kümesinde doğruluk %83 (sürüm 2, top-3 %94); yemek bölgeleri için YOLO). Akış Flutter → backend → `food-vision-service` (`POST /predict-food`) şeklindedir; uygulama servise doğrudan bağlanmaz.

1. **Fotoğraf kontrolü (backend):** Türüne dosyanın ilk baytları karar verir (JPG, PNG, WEBP), adı ya da bildirilen türü değil. Boş dosya, 5 MB'tan büyük dosya ve başlığında 50 megapikselden büyük resim bildiren JPG/PNG gönderilmeden reddedilir. Bu sonuncusu, küçük bir dosyanın açılınca gigabaytlarca bellek istemesini ("decompression bomb") önler. Servise istemcinin dosya adı değil `meal.jpg` / `meal.png` / `meal.webp` gider.
2. **Tahmin:** Modelin tahminleri güvene göre sıralanır, en fazla 3 tanesi döner. `confidenceLevel` (sözleşme 1.2): `HIGH` (≥ %80, en iyi tahmin seçili, tek dokunuşla onay), `MEDIUM` (%50–80, ilk 3 gösterilir, en iyisi seçili), `LOW` (< %50, seçili tahmin yok). En iyi tahmin %50'nin altındaysa `lowConfidence: true` olur; uygulama o zaman ilk tahmini önermek yerine hastaya seçtirmeli.
   **Kötü fotoğraf hata değildir:** Servis yemek olmayan (`isFood: false`, `foodScore`) ya da karanlık / aşırı parlak / bulanık (`quality.ok: false`, `quality.issues`: `TOO_DARK`, `TOO_BRIGHT`, `BLURRY`) fotoğrafa da 200 döner. Tahminler yine gelir ama `lowConfidence: true` olur; uygulama yeniden çekim ister, hasta isterse tahminlerden birini seçebilir. `modelVersion` modelin tam sürümüdür (`resnet50-3bc8900d`).
   **Birden fazla yemek:** Servis tabaktaki yemek bölgelerini YOLO ile bulur, her bölgeyi kırpıp aynı ResNet50 ile sınıflandırır. Cevaptaki `items` her bölgeyi (`box`: fotoğrafa göre 0–1, en fazla 5 bölge) kendi tahminleri ve `lowConfidence`'ı ile verir; iki ya da daha fazla bölge varsa `multipleFoods: true` olur ve uygulama yemekleri tek tek gösterir. Servis bölge bulamazsa `items` boştur, `predictions` her zaman vardır.
3. **Besin değerleri ve porsiyon:** Her tahmin `food_catalog`'daki adla eşleşir (bütün cevap için tek sorgu). 125 yemeğin hepsinde 100 g'daki kalori, karbonhidrat, protein ve yağ ile tipik porsiyon vardır (V10, V13); `…PerServing` = değer × porsiyon / 100. `portionOptions` tek dokunuşla seçilen üç porsiyondur: `SMALL` (porsiyonun yarısı), `MEDIUM` (tipik porsiyon), `LARGE` (1,5 katı). Başka bir miktar için `POST /ai/food/nutrition`. Bunlar **kaba tahminlerdir** (`nutritionVerified: false`). Admin değerleri web panelinden düzeltip doğrulayabilir (`/admin/foods`); doğrulanan yemek `nutritionVerified: true` döner.
4. **Onayla / düzenle:** Hasta yanlış yemeği `GET /ai/food/search` ile değiştirir, miktarı seçer; `POST /ai/food/nutrition` yemeklerin ve öğünün değerlerini hesaplar. Değeri bilinmeyen bir yemek toplamda 0 sayılmaz (`totals.complete: false`), o zaman karbonhidrat hastaya sorulur.
5. **Kayıt:** `/ai/food` hiçbir şey kaydetmez ve fotoğraf saklanmaz (EXIF/GPS de). Hasta yemeği ve miktarı onaylayınca (gerekirse düzeltince) uygulama öğünü `POST /patients/{id}/meal-logs` ile `source: AI_PHOTO`, isteğe bağlı `aiConfidence` (seçilen tahminin `confidence`'ı) ve `aiFeedback` (modelin tahmini ve hastanın seçimi, `ai_feedback` tablosuna) ile kaydeder. Hasta yemeği değiştirdiyse de kaynak `AI_PHOTO` kalır; güven boş bırakılabilir.

- **Fotoğraf saklanmaz:** Backend fotoğrafı yalnız bellekte tutar. Servisin `/predict-food` ucu da diske yazmaz; diske yazan eski `/upload-image` ucu servisten kaldırıldı (F-2 kapandı).
- **Günlük sınır:** Giriş yapan kullanıcı başına günde 5 fotoğraf (`FoodRecognitionService.MAX_PHOTOS_PER_DAY`). 6. fotoğraf modele gitmeden **429** alır; `Retry-After` gece yarısına (Europe/Istanbul) kalan saniyedir. Geçersiz dosya (400) ve servisin cevap veremediği fotoğraf (422, 502, 503) haktan düşmez. Karanlık, bulanık ya da yemek olmayan fotoğraf düşer, çünkü model onu da çalıştırır. Aile üyesinin yemeğini çeken bakıcı kendi hakkını kullanır. Yalnız sayı saklanır (`food_photo_usage`, V18); aynı anda gelen istekler sınırı aşamaz.
- **Hatalar:** Servis kapalı ya da yanıt vermiyor → **503**. Servis görüntüyü kullanamadı (bozuk dosya, kendi sınırları) → **422**, servisin kısa açıklamasıyla. Servis hata verdi ya da beklenmeyen bir cevap döndü (boş tahmin listesi, 0–1 dışında güven, `pizza` / `cig_kofte` biçiminde olmayan sınıf adı, fotoğrafın dışına taşan ya da ters bir bölge kutusu, 10'dan fazla bölge) → **502**.
- **Ayar:** `FOOD_VISION_BASE_URL`; bağlantı için 2 sn, cevap için 30 sn beklenir (`diamate.food-vision` in `application.yml`). Docker Compose'da `http://food-vision:8001`.
- **İnsülin için değil:** Cevaptaki `note` alanı bunu hastaya söyler. Değerler hiçbir zaman doz hesabında kullanılmamalı.

### Güvenlik

- **Giriş kilidi:** Aynı hesaba üst üste **5** hatalı şifre girilirse hesap **15 dakika** kilitlenir. Kilitliyken doğru şifre de kabul edilmez; cevap **429** + `Retry-After` olur. Başarılı giriş sayacı sıfırlar. Kilit yalnızca yeni girişleri durdurur; daha önce açılmış oturumlar devam eder. Hatalı denemeler veritabanında tek bir `UPDATE ... + 1` ile sayıldığı için paralel denemeler birbirinin sayısını ezemez.
- **Pasif hesap ve rol değişikliği:** Token'ın imzası, süresi ve `iss` alanı doğruysa her istekte hesabın hâlâ aktif olup olmadığı ve rolünün token'daki rolle aynı olup olmadığı da kontrol edilir (tek sorgu). Hesap pasife alınır, silinir ya da rolü değişirse, eski token'lar süreleri dolmadan **hemen 401** almaya başlar.
- **Token nasıl kabul edilir:** Token yalnızca `Authorization: Bearer <token>` başlığından okunur. URL'de (`?access_token=`) gelen token kabul edilmez, çünkü URL'ler sunucu ve proxy log'larına yazılır. `Basic` (kullanıcı adı + şifre) başlığı da kabul edilmez. Başka bir anahtarla imzalanmış, imzasız (`alg: none`), içeriği değiştirilmiş, başka bir `iss` değeri taşıyan ya da `role` alanı olmayan token **401** alır. Bu kurallar `RbacWebTest`'te ve Postman'deki "Auth flow (Week 2 Day 2)" klasöründe denenir.
- **Token içeriği:** `iss`, `sub` (kullanıcı id'si), `role`, `sid` (oturum id'si, V11), `iat`, `exp`. Ad, e-posta ya da sağlık verisi yoktur (`JwtServiceTest`).
- **Süre dolumu:** Token `JWT_EXPIRATION` sonunda geçersiz olur. Spring'in varsayılan **60 saniyelik saat toleransı** yüzünden `exp`'ten sonraki 60 saniye içinde hâlâ kabul edilir; sonra **401** alır. Bu davranış `JWT_EXPIRATION=1m` ile gerçek veritabanında ölçüldü (5. gün).
- **`JWT_SECRET`:** Takımın ortak geliştirme anahtarı `.env` dosyasıyla paylaşılıyor. Bu anahtarı bilen herkes, ortak Neon veritabanındaki her kullanıcı (ADMIN dahil) için geçerli bir token üretebilir. Bu yüzden **üretim ortamı mutlaka ayrı ve yalnızca sunucuda duran bir anahtar** kullanmalı (`openssl rand -base64 64`). Anahtar sızarsa değiştirilmesi yeterlidir: eski anahtarla imzalanmış tüm token'lar o anda geçersiz olur.
- **Doktor hesabı:** Doktorlar kendileri kayıt olamaz: `POST /auth/register` `CLINICIAN` rolünü 400 ile reddeder. Doktor hesabını admin web panelinden açar (`POST /admin/clinicians`, geçici şifreyle) ve gerekirse `PATCH /admin/users/{id}/status` ile durdurur (Aralık 2026, hocanın isteği; sertifika kontrolü istenmedi). Doktor hesabı yine tek başına hiçbir hastanın verisine ulaşamaz: veri yalnızca hastanın o e-postayı kendisi davet etmesi ve hesabın daveti kabul etmesiyle paylaşılır (`fn_can_access`).
- **Hesabı durdurma:** `ADMIN`, ele geçirilmiş ya da kötüye kullanılan bir hesabı `PATCH /admin/users/{id}/status` ile durdurabilir; hesabın token'ları hemen 401 alır.
- **Herkese açık adreslerde token yok sayılır:** `/auth/register`, `/auth/login`, `/auth/refresh`, `/auth/password/forgot`, `/auth/password/reset` ve `/health` adreslerinde `Authorization` başlığı okunmaz. Böylece uygulama, giriş ekranında süresi dolmuş eski token'ı göndermeye devam etse de giriş yapılabilir.
- **Metin:** JSON'daki tüm metin alanlarında kontrol karakterleri (örn. NUL) reddedilir (**400**). Satır sonu ve tab serbesttir. NUL karakteri PostgreSQL'e yazılamıyordu.
- **JSON'da aynı alan iki kez** (`{"glucoseValue":120,"glucoseValue":600}`) → **400** `errors.glucoseValue: "Must appear only once"` (`spring.jackson.read.strict-duplicate-detection`). Aksi halde bir proxy ya da log ilk değeri, backend ikinciyi görürdü.
- **Sunucunun belirlediği alanlar** (`id`, `patientId`, `enteredBy`, `createdAt`, `deletedAt` …) istek gövdesinde gelirse yok sayılır; hasta id'si URL'den alınıp token'la karşılaştırılır. `source` yalnızca `MANUAL` ya da `AI_ASSISTANT` olabilir, öğünde ayrıca `AI_PHOTO` (`CGM`, `PUMP` … → 400).
- **Sayılar:** Jackson bir sayıyı en fazla 1000 karakter okur. `ai-entries`'te `value` en fazla 100000 ve 3 ondalık olabilir (5. gün, S-1: `1e999999999` gibi kısa bir sayı dönüşüm sırasında milyar basamaklı bir metne dönüşüp belleği tüketebiliyordu).
- **Sayfa:** `page × size` 2³¹'i geçemez (**400** `errors.page`); önceden çok büyük bir `page` 500 veriyordu (5. gün, S-2).
- **İstek boyutu:** 1 MB'tan büyük gövde okunmadan **413** ile reddedilir. Bu kontrol filtre zincirinin en başında, Spring Security'den önce çalışır; `Content-Length` olmayan isteklerde baytlar okunurken sayılır. İki istisna var: `POST /api/v1/ai/voice` ses kaydı için 11 MB (10 MB dosya + multipart başlıkları; `spring.servlet.multipart` de 10/11 MB), `POST /api/v1/ai/food` yemek fotoğrafı için 6 MB (5 MB fotoğraf + başlıklar). Multipart parçaları yalnızca bu iki endpoint istediğinde okunur (`resolve-lazily`), başka adrese gönderilen multipart istek belleğe ya da diske alınmaz. Ses dosyasının türüne uzantı karar verir; yapay zekâ servisine istemcinin dosya adı değil `recording.<uzantı>` gider.
- **Denetim kaydı (`audit_logs`):** `REGISTER` (rol ve hesabın aktif açılıp açılmadığı), `LOGIN`, `LOGIN_FAILED` (sebebiyle: `UNKNOWN_EMAIL`, `WRONG_PASSWORD`, `ACCOUNT_LOCKED`, `ACCOUNT_DISABLED`), `ACCOUNT_LOCKED`, `VIEW_PATIENT_DATA`, `HEALTH_LOG_CREATED` (hastadan başkasının kayıt eklemesi, örn. doktorun tahlili; hastanın kendi girişi yazılmaz) / `HEALTH_LOG_UPDATED` / `HEALTH_LOG_DELETED` (hangi kayıt, kim; eski ya da yeni değer **yazılmaz**). Klinik kayıtlarda `entity_type` kaynağın adıdır (`LAB_RESULTS`, `VITAL_SIGNS`, `SCREENINGS`, `CLINICAL_EVENTS`, `CONDITIONS`, `CLINICAL_NOTES`, `TREATMENT_PLANS`; id'ler ayrı sıralardan geldiği için tek başına `entity_id` yetmez), okumalar `VIEW_PATIENT_DATA` + `CLINICAL`, `ALERT_STATUS_CHANGED`, `CARE_*` (davet, kabul, ret, izin, iptal), `ACCOUNT_STATUS_CHANGED`, `CLINICIAN_CREATED` (admin'in doktor hesabı açması; ad, e-posta ve şifre yazılmaz), `ADMIN_SEEDED` (ilk adminin ortam değişkenlerinden açılması), `FOOD_*` (admin'in yemek kataloğu değişikliği, `entity_type` `FOOD`), `ACCESS_DENIED` (giriş yapmış birinin rolü yüzünden aldığı 403: metot ve adres, sorgu dizesi olmadan) ve `AUDIT_LOG_VIEWED` (admin'in denetim kaydını okuması) olayları yazılır. Değişiklik ile denetim satırı aynı transaction'dadır. Tablo yalnızca eklemeye açıktır: `UPDATE`, `DELETE` ve `TRUNCATE`'i veritabanındaki bir trigger reddeder (gerçek veritabanında denendi). Hasta kendi erişim geçmişini `GET /patients/{id}/access-log` ile, admin tüm kayıtları `GET /admin/audit-logs` ile görür. `VIEW_PATIENT_DATA`, bir hastanın verisini **başka biri** okuduğunda (doktor, bakıcı ya da reddedilen bir deneme) hangi veri türünün okunduğu (`entity_type`) ve sonucuyla (`success`) birlikte kaydedilir. Her kayıtta IP adresi ve User-Agent bulunur. Nginx arkasında gerçek istemci IP'si `X-Forwarded-For` başlığından alınır (`server.forward-headers-strategy: native`). Tomcat bu başlığa yalnızca iç ağdaki bir proxy'den gelirse güvenir, internetten gelen sahte bir başlık dikkate alınmaz. Şifre, token ve sağlık verisi **asla** yazılmaz. Bilinmeyen bir e-postayla yapılan denemede yazılan e-posta da saklanmaz, çünkü kullanıcılar bazen şifrelerini e-posta alanına yazar.
- **Kayıt kuralları:**
  - **Ad ve soyad:** Her dilden harf; aralarında boşluk, kesme işareti (`'` ve `’`), tire ve nokta olabilir (`Ayşe Nur`, `O'Brien`, `Jean-Luc`). Rakam, sembol ve emoji kabul edilmez.
  - **Şifre:** En az 8 karakter ve en fazla 72 byte (BCrypt sınırı). Yaygın şifreler listesinde (`src/main/resources/security/common-passwords.txt`) bulunan şifreler ve e-posta adresinin kendisi reddedilir. Bu kurallar NIST SP 800-63B'yi izler; "büyük harf + rakam + sembol" zorunluluğu yoktur.
- **Başlıklar:** Spring Security varsayılanları açık: `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Cache-Control: no-store`.
- **Doğum tarihi:** En az 16 yaş ve en fazla 120 yıl önce (daha eskisi yazım hatası sayılır; 400 + `errors.dateOfBirth`).
- **Oturum, refresh token ve çıkış (24 Kasım, S-C):** Access token kısa ömürlüdür (`JWT_EXPIRATION`, varsayılan 15 dk); uygulama süresi dolunca `POST /auth/refresh` ile yenisini alır. Refresh token 256 bit rastgele bir değerdir, veritabanında yalnız SHA-256'sı tutulur (`auth_sessions`), her kullanımda yenisiyle değişir (rotation) ve son kullanımından `JWT_REFRESH_EXPIRATION` (varsayılan 30 gün) sonra geçersiz olur. Değiştirilmiş (eski) bir refresh token tekrar gelirse kopyalanmış demektir: oturum kapanır ve `REFRESH_TOKEN_REUSED` yazılır. `POST /auth/logout` oturumu sunucuda kapatır; access token'ın içindeki `sid` her istekte kontrol edildiği için token süresi dolmadan **hemen 401** alır. Testler: `AuthSessionServiceTest`, `AuthServiceTest`, `AuthControllerTest`, gerçek veritabanında `RefreshTokenIntegrationTest`. Uygulama tarafı: `Frontend/lib/services/api_client.dart` (tek seferde yenileme, 401'de bir kez yenile ve tekrar dene) ve `token_storage.dart` (refresh token yalnız secure storage'da).
- **API dokümanı:** `API_DOCS_ENABLED=true` iken Swagger UI `/swagger-ui.html`, OpenAPI açıklaması `/v3/api-docs` (springdoc). Varsayılan ve production'da kapalı. Kullanım: `docs/DEVELOPER_GUIDE.md`.
- **Kapsam dışı (sonraki işler):** 2FA, e-posta doğrulama, doktorun lisansının doğrulanması (doktoru admin açar, bkz. "Doktor hesabı"). OWASP Top 10 değerlendirmesi ve kabul edilen riskler: `docs/BACKEND_REVIEW.md` bölüm 15; güncel özet ve açık kalanlar `docs/SECURITY.md`. Giriş ve kayıt için IP başına hız sınırı tam stack'teki Nginx'te (23 Kasım; `SECURITY.md` bölüm 8).

## Paket yapısı

```
com.diamate.backend
├── api
│   ├── controller   HTTP katmanı (endpoint'ler)
│   └── dto
│       ├── request  API'ye gelen veriler (doğrulama kuralları burada)
│       └── response API'den dönen veriler
├── service          iş mantığı
├── repository       veritabanı erişimi (Spring Data JPA, yer yer düz SQL)
├── entity           JPA entity'leri (veritabanı tabloları)
├── security         BCrypt, JWT üretimi/doğrulaması, güvenlik kuralları
├── ai               FastAPI yapay zekâ servisine giden HTTP istemcisi
└── exception        uygulama hataları ve merkezi hata yönetimi
```

Veritabanı şeması ve eşleme notları: `../Database/docs/BACKEND_NOTES.md`, `../Database/docs/DATA_DICTIONARY.md`.

Mimari, auth/JWT akışı, endpoint envanteri, test kapsamı ve açık bulgular (2. hafta, 1. gün incelemesi): `docs/BACKEND_REVIEW.md`.

Güncel güvenlik durumu (kimlik doğrulama, yetki, paylaşım, AI, denetim kaydı, hata yönetimi, Nginx/Docker, OWASP eşlemesi ve açık kalanlar): `docs/SECURITY.md`.
