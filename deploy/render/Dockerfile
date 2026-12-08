# Pingo on Render (free web service). Media → Supabase Storage (S3), database → Supabase Postgres.
FROM golang:1.26-bookworm AS build
WORKDIR /src
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/pingod ./cmd/pingod

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates ffmpeg \
 && rm -rf /var/lib/apt/lists/* && useradd -r -u 10001 -m pingo
COPY --from=build /out/pingod /usr/local/bin/pingod
# Prebuilt Flutter web app (iPhone users: open in Safari → Add to Home Screen).
COPY deploy/render/web /srv/web
# The Android APK served at /download (no third-party file host needed).
COPY deploy/render/downloads /srv/downloads
USER pingo
ENV PINGO_ENV=production PINGO_WEB_DIR=/srv/web PINGO_DOWNLOADS_DIR=/srv/downloads PINGO_BLOB_STORE=s3 PINGO_TRUST_PROXY=true PINGO_AUTO_MIGRATE=true
ENTRYPOINT ["pingod"]
