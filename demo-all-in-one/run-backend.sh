#!/usr/bin/env bash
# The Spring Boot backend inside the one-container demo. Same settings as the backend service of docker-compose.yml,
# with two differences: everything is on 127.0.0.1, and the backend applies the Flyway migrations itself (as the
# database owner, through spring.flyway.user) instead of a separate migrate container. The application still connects
# as diamate_app (data only, no DDL).
set -euo pipefail

until pg_isready -q -h 127.0.0.1 -p 5432; do sleep 1; done

owner_password="$POSTGRES_PASSWORD"   # secrets.env: POSTGRES_PASSWORD is the owner's; read it before it is replaced
export SPRING_FLYWAY_ENABLED=true SPRING_FLYWAY_USER=diamate SPRING_FLYWAY_PASSWORD="$owner_password"
export POSTGRES_HOST=127.0.0.1 POSTGRES_PORT=5432 POSTGRES_DB=diamate POSTGRES_SSLMODE=disable
export POSTGRES_USER=diamate_app
export POSTGRES_PASSWORD="$APP_DB_PASSWORD"
export JWT_EXPIRATION="${JWT_EXPIRATION:-15m}" JWT_REFRESH_EXPIRATION="${JWT_REFRESH_EXPIRATION:-30d}"
# The demo shows the API: Swagger UI on (https://localhost:8443/swagger-ui.html).
export API_DOCS_ENABLED="${API_DOCS_ENABLED:-true}"
export AI_SERVICE_BASE_URL=http://127.0.0.1:8000 FOOD_VISION_BASE_URL=http://127.0.0.1:8001
export SERVER_ADDRESS=127.0.0.1 SERVER_PORT=8080

exec java -XX:MaxRAMPercentage=40 -jar /opt/backend/app.jar
