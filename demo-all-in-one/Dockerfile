# DiaMate demo in ONE container: PostgreSQL 17 + Spring Boot backend + AI service (FastAPI) + Food Vision (ResNet50 +
# YOLO) + the doctor & admin web panel + Nginx (HTTPS), started by supervisord. Same code and data as the compose
# stack with the demo seed (Database/docker/demo), packed into one image so the whole demo runs with one `docker run`. See demo-all-in-one/README.md.
#
# Build from the REPOSITORY ROOT (the build needs backend/, frontend/, ai-service/, food-vision-service/, Database/, Dataset/unified/):
#   docker build -f demo-all-in-one/Dockerfile -t diamate-demo-all-in-one .
# Only the folders listed in Dockerfile.dockerignore go into the build context (not Dataset/sources, .env, nginx/ssl).
#
# Needs three things that are not in Git (shared separately): food-vision-service/models/best_resnet50_foodvision.pth,
# Dataset/unified/ and Database/data/ (timeline.csv, sources.csv).
#
# FOR DEMONSTRATION ONLY: one container, self-signed certificate, demo accounts with a published password.

# ---------------------------------------------------------------- backend jar (same as backend/Dockerfile)
FROM maven:3.9-eclipse-temurin-21 AS backend
WORKDIR /build
COPY backend/pom.xml .
RUN mvn -B -q dependency:go-offline
COPY backend/src ./src
RUN mvn -B -q -DskipTests package

# ---------------------------------------------------------------- web panel (same as frontend/Dockerfile.panel)
FROM ghcr.io/cirruslabs/flutter:3.44.0 AS panel
WORKDIR /app
COPY frontend/pubspec.yaml frontend/pubspec.lock ./
RUN flutter pub get
COPY frontend/ .
RUN flutter build web -t lib/main_web.dart --release \
      --base-href /panel/ \
      --no-web-resources-cdn \
      --dart-define=API_SAME_ORIGIN=true

# ---------------------------------------------------------------- Java runtime and the demo itself
FROM eclipse-temurin:21-jre AS jre

FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    JAVA_HOME=/opt/java/openjdk \
    LANG=C.UTF-8
ENV PATH="${JAVA_HOME}/bin:/usr/lib/postgresql/17/bin:${PATH}"

# PostgreSQL 17 (Debian's own package), Nginx, supervisord, OpenSSL for the certificate, and the libraries OpenCV
# needs (pulled in by ultralytics).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
         postgresql-17 nginx supervisor openssl curl ca-certificates libgl1 libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/nginx/sites-enabled/default \
    # The package creates a default cluster; the demo makes its own under /data at the first start.
    && rm -rf /var/lib/postgresql/17/main /etc/postgresql/17/main

COPY --from=jre /opt/java/openjdk /opt/java/openjdk

# One virtual environment per Python service: their pinned versions differ (fastapi, numpy, ...).
# AI service (risk prediction, voice logging with Whisper), as ai-service/Dockerfile.
COPY ai-service/requirements.txt /opt/ai-service/requirements.txt
RUN python -m venv /opt/venv-ai \
    && /opt/venv-ai/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/venv-ai/bin/pip install --no-cache-dir -r /opt/ai-service/requirements.txt
COPY ai-service/ /opt/ai-service/
ARG WHISPER_MODEL_SIZE=base
ENV WHISPER_MODEL_SIZE=${WHISPER_MODEL_SIZE} \
    HF_HOME=/opt/hf-cache
RUN cd /opt/ai-service \
    && /opt/venv-ai/bin/python scripts/train_demo_model.py \
    && /opt/venv-ai/bin/python scripts/download_whisper_model.py

# Food Vision, as food-vision-service/Dockerfile: CPU-only PyTorch, YOLO weights downloaded while building.
COPY food-vision-service/requirements.txt /opt/food-vision/requirements.txt
RUN python -m venv /opt/venv-food \
    && /opt/venv-food/bin/pip install --no-cache-dir --upgrade pip \
    && /opt/venv-food/bin/pip install --no-cache-dir torch==2.13.0 torchvision==0.28.0 \
         --index-url https://download.pytorch.org/whl/cpu \
    && /opt/venv-food/bin/pip install --no-cache-dir -r /opt/food-vision/requirements.txt
ENV YOLO_CONFIG_DIR=/tmp/Ultralytics \
    FOOD_VISION_DETECTOR=/opt/yolo/yolo26n.pt
RUN mkdir -p /opt/yolo && cd /opt/yolo \
    && /opt/venv-food/bin/python -c "from ultralytics import YOLO; YOLO('yolo26n.pt')"
COPY food-vision-service/app.py /opt/food-vision/app.py
COPY food-vision-service/models/ /opt/food-vision/models/
# Fail the build (not the demo) when the trained weights are missing.
RUN test -s /opt/food-vision/models/best_resnet50_foodvision.pth \
    || (echo "food-vision-service/models/best_resnet50_foodvision.pth is missing (not in Git, ask Ayşenur)" && exit 1)

# Backend and panel from the build stages.
COPY --from=backend /build/target/*.jar /opt/backend/app.jar
COPY --from=panel /app/build/web /usr/share/nginx/html/panel

# Database scripts and the open research data, at the paths the demo init scripts expect (/project/...).
COPY Database/ /project/Database/
COPY Dataset/unified/ /project/Dataset/unified/
# Fail the build (not the first start) when the research data is missing.
RUN test -s /project/Dataset/unified/patients.csv && test -s /project/Database/data/timeline.csv \
    || (echo "Dataset/unified/ or Database/data/ is missing (not in Git, shared separately)" && exit 1)

# Nginx: the stack's own config (nginx/default.conf.template), filled in at start by the entrypoint.
COPY nginx/default.conf.template /opt/diamate/nginx-main.conf.template
COPY nginx/make-dev-cert.sh /opt/diamate/cert/make-dev-cert.sh
COPY demo-all-in-one/panel.conf /etc/nginx/conf.d/panel.conf
COPY demo-all-in-one/supervisord.conf /etc/supervisor/supervisord.conf
COPY demo-all-in-one/entrypoint.sh demo-all-in-one/run-backend.sh /opt/diamate/

# Unprivileged users for the services (supervisord starts each one as its user).
RUN useradd --system --no-create-home --shell /usr/sbin/nologin diamate \
    && useradd --system --no-create-home --shell /usr/sbin/nologin aiservice \
    && useradd --system --no-create-home --shell /usr/sbin/nologin foodvision \
    && chmod 755 /opt/diamate/*.sh /opt/diamate/cert/make-dev-cert.sh \
    && mkdir -p /tmp/Ultralytics && chown foodvision /tmp/Ultralytics \
    && chown -R aiservice /opt/hf-cache

# Everything that changes at run time: the database, the generated secrets and the certificate.
VOLUME /data
EXPOSE 443 80

HEALTHCHECK --interval=15s --timeout=5s --start-period=600s --retries=5 \
    CMD curl -fsk https://localhost/actuator/health | grep -q '"UP"' || exit 1

ENTRYPOINT ["/opt/diamate/entrypoint.sh"]
