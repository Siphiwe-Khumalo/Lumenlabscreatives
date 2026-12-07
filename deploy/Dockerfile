# Pingo API server (Go) — multi-arch (x86_64 and ARM, e.g. Oracle Ampere).
FROM golang:1.26-bookworm AS build
WORKDIR /src
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/pingod ./cmd/pingod

FROM debian:bookworm-slim
# ffmpeg: video posters/renditions, video stickers with sound, GIFs from video.
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates ffmpeg wget \
 && rm -rf /var/lib/apt/lists/* && useradd -r -u 10001 -m pingo && mkdir -p /data/media && chown -R pingo /data
COPY --from=build /out/pingod /usr/local/bin/pingod
USER pingo
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --retries=3 CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1
ENTRYPOINT ["pingod"]
