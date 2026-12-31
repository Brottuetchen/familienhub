# Familienhub – Backend + Web-App in einem Image

# 1) Build the Flutter web app (same UI as the Android app)
#    Flutter comes from the official release archive, pinned to the version the CI uses (.github/workflows/*.yml).
#    ghcr.io/cirruslabs/flutter stopped at 3.44 (Dart 3.12); since 2026-11-03 `pub get` failed there and no new image
#    was published. Build locally with an existing Flutter image instead: --build-arg FLUTTER_IMAGE=<image>
ARG FLUTTER_IMAGE=flutter-sdk
FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS flutter-sdk
ARG FLUTTER_VERSION=3.47.7
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
    | tar -xJ -C /opt
ENV PATH=/opt/flutter/bin:$PATH
RUN git config --global --add safe.directory '*' && flutter config --no-analytics >/dev/null && flutter precache --web

# The web build is the same for every CPU, so it runs natively on the build machine
FROM --platform=$BUILDPLATFORM ${FLUTTER_IMAGE} AS web
ARG FH_VERSION=dev
USER root
# Flutter-SDK kann einem anderen Nutzer gehören (z. B. lokales Image) → Git-Prüfung abschalten
RUN git config --global --add safe.directory '*'
WORKDIR /src/app
COPY app/pubspec.yaml app/pubspec.lock ./
RUN flutter pub get
COPY app/ ./
# --no-web-resources-cdn: CanvasKit vom eigenen Server statt von gstatic.com
RUN flutter build web --release --no-web-resources-cdn --dart-define=FH_VERSION=${FH_VERSION} \
    && tool/local_fonts.sh build/web

# 2) Backend
FROM python:3.12-slim
ARG FH_VERSION=dev

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    FH_VERSION=${FH_VERSION}

WORKDIR /app

# Dependencies zuerst (Layer-Caching)
COPY backend/requirements.txt ./backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt

COPY backend/ ./backend/
COPY --from=web /src/app/build/web/ ./public/

WORKDIR /app/backend

# Nicht als root laufen. Feste UID, damit eingebundene Dateien (z. B. Firebase-Dienstkonto) passend
# freigegeben werden können: chown 10001:10001 <datei> auf dem Host.
RUN useradd --system --uid 10001 --user-group --no-create-home --shell /usr/sbin/nologin familienhub
# /app/data holds state of the hub itself (generated SECRET_KEY). Mount a volume here so it survives
# container re-creation; a fresh named volume inherits this ownership.
RUN mkdir -p /app/data && chown 10001:10001 /app/data
ENV DATA_DIR=/app/data
VOLUME ["/app/data"]
USER 10001:10001

EXPOSE 8000

# Healthcheck gegen den API-Health-Endpoint
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/api/health').status==200 else 1)" || exit 1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
