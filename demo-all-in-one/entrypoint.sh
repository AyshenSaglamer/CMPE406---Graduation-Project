#!/usr/bin/env bash
# First start: creates the secrets, the certificate and the demo database under /data. Every start: writes the Nginx
# config, then hands over to supervisord (PostgreSQL, AI service, Food Vision, backend, Nginx).
set -euo pipefail

DATA=/data
PGDATA="$DATA/postgres"
SECRETS="$DATA/secrets.env"
OWNER=diamate          # database owner (= POSTGRES_USER of the compose stack); runs the migrations
DB=diamate
export HTTPS_PORT="${HTTPS_PORT:-8443}"   # the HOST port mapped to 443: used in redirects and the Host header
export SERVER_NAME="${SERVER_NAME:-_}"

say() { printf '\033[1;36m[demo] %s\033[0m\n' "$*"; }

mkdir -p "$DATA"

# ---- secrets: random, made once and kept in the volume (never in the image)
if [[ ! -f "$SECRETS" ]]; then
    say "Creating random secrets ($SECRETS)"
    umask 077
    cat > "$SECRETS" <<EOF
POSTGRES_PASSWORD=$(openssl rand -hex 24)
APP_DB_PASSWORD=$(openssl rand -hex 24)
JWT_SECRET=$(openssl rand -base64 64 | tr -d '\n')
EOF
    umask 022
fi
set -a; . "$SECRETS"; set +a

# ---- certificate: a mounted one (/certs/server.crt + server.key, e.g. the repo's nginx/ssl) or one made here
if [[ -s /certs/server.crt && -s /certs/server.key ]]; then
    export SSL_CERTIFICATE=/certs/server.crt SSL_CERTIFICATE_KEY=/certs/server.key
    say "Using the mounted certificate /certs/server.crt"
else
    mkdir -p "$DATA/ssl"
    ln -sfn "$DATA/ssl" /opt/diamate/cert/ssl
    /opt/diamate/cert/make-dev-cert.sh >/dev/null
    export SSL_CERTIFICATE="$DATA/ssl/server.crt" SSL_CERTIFICATE_KEY="$DATA/ssl/server.key"
    say "Certificate: $DATA/ssl/server.crt (trust $DATA/ssl/ca.crt on a device; copy it out with docker cp)"
fi

# ---- Nginx: the stack's own config, with the other containers' addresses replaced by localhost
python3 - <<'PY'
import os, re
text = open("/opt/diamate/nginx-main.conf.template").read()
values = {
    "SERVER_NAME": os.environ["SERVER_NAME"],
    "HTTPS_PORT": os.environ["HTTPS_PORT"],
    "SSL_CERTIFICATE": os.environ["SSL_CERTIFICATE"],
    "SSL_CERTIFICATE_KEY": os.environ["SSL_CERTIFICATE_KEY"],
    "AUTH_RATE_LIMIT": os.environ.get("AUTH_RATE_LIMIT", "10r/m"),
    "AUTH_RATE_BURST": os.environ.get("AUTH_RATE_BURST", "5"),
}
text = re.sub(r"\$\{(\w+)\}", lambda m: values.get(m.group(1), m.group(0)), text)
# One container: no Docker DNS, the services listen on 127.0.0.1.
text = re.sub(r"^\s*resolver .*$", "", text, flags=re.M)
# Debian's nginx.conf already has "server_tokens off;" in the http block; a second one at that level is an error.
text = re.sub(r"^server_tokens off;$", "", text, flags=re.M)
text = text.replace("http://backend:8080", "http://127.0.0.1:8080").replace("http://panel:8080", "http://127.0.0.1:8082")
open("/etc/nginx/conf.d/diamate.conf", "w").write(text)
PY
nginx -t -q

# ---- database: created and filled once, exactly like the compose demo's first start
run_sql() { psql -v ON_ERROR_STOP=1 -X -q -U "$OWNER" -d "$DB" -h /var/run/postgresql -f "$1"; }

if [[ ! -f "$PGDATA/.diamate-ready" ]]; then
    say "First start: creating the demo database (research data + 12 demo accounts, under a minute)"
    rm -rf "$PGDATA"
    mkdir -p "$PGDATA" /var/run/postgresql
    chown postgres:postgres "$PGDATA" /var/run/postgresql
    chmod 700 "$PGDATA"
    pwfile="$(mktemp)"; printf '%s' "$POSTGRES_PASSWORD" > "$pwfile"; chown postgres "$pwfile"
    su postgres -s /bin/bash -c "initdb -D '$PGDATA' -U '$OWNER' --pwfile='$pwfile' -E UTF8 --locale=C.UTF-8 \
        --auth-local=peer --auth-host=scram-sha-256" >/dev/null
    rm -f "$pwfile"
    # The owner connects over the socket while loading (peer auth maps the OS user postgres to it).
    echo "local all $OWNER peer map=demo" > "$PGDATA/pg_hba.conf.new"
    cat "$PGDATA/pg_hba.conf" >> "$PGDATA/pg_hba.conf.new"
    mv "$PGDATA/pg_hba.conf.new" "$PGDATA/pg_hba.conf"
    printf 'demo postgres %s\ndemo root %s\n' "$OWNER" "$OWNER" >> "$PGDATA/pg_ident.conf"
    chown postgres:postgres "$PGDATA"/pg_*.conf

    su postgres -s /bin/bash -c "pg_ctl -D '$PGDATA' -o \"-c listen_addresses=''\" -w start" >/dev/null
    su postgres -s /bin/bash -c "createdb -h /var/run/postgresql -U '$OWNER' -O '$OWNER' '$DB'"

    # Same scripts and order as docker-compose.yml + docker-compose.demo.yml (/docker-entrypoint-initdb.d).
    for f in \
        /project/Database/sql/01_extensions_roles.sql \
        /project/Database/sql/02_research_schema.sql \
        /project/Database/docker/demo/01b_research_load.sql \
        /project/Database/sql/04_research_keys_indexes.sql \
        /project/Database/sql/06_app_schema.sql \
        /project/Database/sql/06b_app_column_comments.sql \
        /project/Database/sql/07_app_functions_views.sql \
        /project/Database/sql/08_reference_seed.sql \
        /project/Database/docker/demo/06b_demo_seed.sql \
        /project/Database/sql/10_grants.sql \
        /project/Database/docker/demo/07b_verify.sql \
        /project/Database/docker/08_app_role_login.sql
    do
        say "  $(basename "$f")"
        run_sql "$f" >/dev/null || { su postgres -s /bin/bash -c "pg_ctl -D '$PGDATA' -m fast stop" || true; \
            echo "Loading $f failed (see above). The next start tries again from the beginning." >&2; exit 1; }
    done

    su postgres -s /bin/bash -c "pg_ctl -D '$PGDATA' -m fast -w stop" >/dev/null
    touch "$PGDATA/.diamate-ready"; chown postgres "$PGDATA/.diamate-ready"
    say "Database ready. The backend applies the Flyway migrations (V2..) when it starts."
fi

say "Starting PostgreSQL, AI service, Food Vision, backend and Nginx (backend ready in about 30-60 s)"
say "Open https://localhost:$HTTPS_PORT/panel/  |  API https://localhost:$HTTPS_PORT/api/v1  |  password of every demo account: DiaMate!2026"
exec /usr/bin/supervisord -n -c /etc/supervisor/supervisord.conf
