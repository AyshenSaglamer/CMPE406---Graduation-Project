FROM python:3.12-slim

WORKDIR /app

ENV PYTHONDONTWRITEBYTECODE=1
ENV PYTHONUNBUFFERED=1

COPY requirements.txt .

RUN pip install --no-cache-dir --upgrade pip \
    && pip install --no-cache-dir -r requirements.txt

COPY . .

# Build the deterministic synthetic XGBoost model used by
# DiaMate's development/demo prediction pipeline.
#
# This model is for software demonstration only.
# It is not clinically validated and must not be used for
# diagnosis, treatment, medication decisions, or dosing.
RUN python scripts/train_demo_model.py

# Preload the Whisper model during the image build so voice logging (POST /voice, backend POST /api/v1/ai/voice)
# does not download it at runtime (team ai-final-integration 03a7003). Without this the first voice request tried to
# fetch the model from Hugging Face and failed with 500. Build with --build-arg WHISPER_MODEL_SIZE=... to bake another
# size; the container's WHISPER_MODEL_SIZE must match it, or the model is downloaded on the first request.
ARG WHISPER_MODEL_SIZE=base
ENV WHISPER_MODEL_SIZE=${WHISPER_MODEL_SIZE}
RUN python scripts/download_whisper_model.py

EXPOSE 8000

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
