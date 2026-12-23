FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    SPOTILARK_MUSIC_DIR=/music \
    SPOTILARK_DATA_DIR=/data \
    SPOTILARK_PORT=8788 \
    SPOTILARK_SCAN_INTERVAL_SECONDS=300 \
    SPOTILARK_NAME="Spotilark Server"

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app ./app

# Non-root user; /data (db + art cache) and /music (read-only media) must be
# accessible. /music is mounted read-only at runtime by compose.
RUN groupadd -r spotilark && useradd -r -g spotilark spotilark \
    && mkdir -p /data /music /data/art \
    && chown -R spotilark:spotilark /data /music /app

USER spotilark

EXPOSE 8788
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8788"]
