# DiaMate ortak geliştirme veritabanı

Melih'in Mac'inde çalışır (Homebrew PostgreSQL 18, port **5435**, veritabanı `diamate`).
`public` (uygulama) + `research` (açık veri) şemalarının ikisi de yüklüdür; Nilsu'nun yerelde bir şey kurmasına gerek yok.
Erişim yalnızca Tailscale ağı üzerinden ve şifreyle (scram) yapılır. Melih'in Mac'i açık ve uyanık olmalıdır.

## Nilsu için kurulum
1. https://tailscale.com/download adresinden Tailscale'i kur, Melih'in davetiyle (veya "Share node" ile) aynı ağa gir.
2. Melih'ten şifreyi **özel kanaldan** (git'e değil) al.
3. `DiaMate/.env` dosyasını `DiaMate/.env.example`'dan kopyala ve şunları yaz:
   ```
   POSTGRES_HOST=melihs-macbook-pro.tailec3a54.ts.net
   POSTGRES_PORT=5435
   POSTGRES_DB=diamate
   POSTGRES_USER=diamate
   POSTGRES_PASSWORD=<melih'ten>
   JWT_SECRET=<ikinizde AYNI olmalı>
   ```
4. Test: `PGPASSWORD=... psql -h melihs-macbook-pro.tailec3a54.ts.net -p 5435 -U diamate -d diamate -c "select count(*) from users"` (12 dönmeli)
5. `mvn spring-boot:run` (veya Eclipse/IDE ile çalıştır) — Flyway eksik migration'ları (V2, V3, ...) otomatik uygular.

## Kurallar
- Şema değişikliği yalnızca `DiaMate/src/main/resources/db/migration/V<n>__aciklama.sql` ile; elle ALTER/DROP yok. Numara çakışmasın.
- `diamate` rolü süper kullanıcı değildir ama tüm nesnelerin sahibidir (Flyway DDL yapabilir).
- Şifreyi ve JWT_SECRET'ı commit'leme (`.env` zaten ignore'da).

## Melih (yönetici) notları
- Servis: `brew services list | grep postgresql@18` (giriş yapınca otomatik başlar). Ayarlar: `/opt/homebrew/var/postgresql@18/postgresql.conf` ve `pg_hba.conf` (özgün kopyalar `.orig`).
- Yedek: `pg_dump -h localhost -p 5435 -U diamate -Fc diamate > diamate_$(date +%F).dump`
- Sıfırdan kur: `PGPORT=5435 PGUSER=diamate ./install_mac.sh --reset` (hepsini siler!)
- Kimlik bilgileri: `~/diamate-shared-db.env` (chmod 600, repo dışında).
