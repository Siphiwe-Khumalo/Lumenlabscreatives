#!/usr/bin/env bash
# Publishes a Pingo release record. The APK itself must already be uploaded to HTTPS hosting you control.
#   PINGO_API=https://api.example.com PINGO_ADMIN_TOKEN=... tools/release.sh android 1.2.0 3 build/app-release.apk https://dl.example.com/pingo-1.2.0.apk "Notes" [min_supported] [mandatory]
#   PINGO_API=... PINGO_ADMIN_TOKEN=... tools/release.sh ios 1.2.0 3 - https://testflight.apple.com/join/XXXX "Notes"
# Releases are created unpublished; publish with:
#   curl -X PATCH -H "Authorization: Bearer $PINGO_ADMIN_TOKEN" -d '{"published":true}' $PINGO_API/v1/admin/releases/<id>
set -euo pipefail
platform=$1 version=$2 build=$3 file=$4 url=$5 notes=${6:-} min=${7:-1} mandatory=${8:-false}
: "${PINGO_API:?set PINGO_API}" "${PINGO_ADMIN_TOKEN:?set PINGO_ADMIN_TOKEN}"
sha=null size=null
if [ "$file" != "-" ]; then
  sha="\"$(sha256sum "$file" | cut -d' ' -f1)\""
  size=$(stat -c %s "$file")
  if command -v apksigner >/dev/null; then apksigner verify --print-certs "$file" | grep -m1 "SHA-256 digest"; fi
fi
body=$(python3 -c 'import json,sys; a=sys.argv; print(json.dumps({"platform":a[1],"version":a[2],"build":int(a[3]),"url":a[4],"notes":a[5],"min_supported":int(a[6]),"mandatory":a[7]=="true","sha256":json.loads(a[8]),"size_bytes":json.loads(a[9])}))' \
  "$platform" "$version" "$build" "$url" "$notes" "$min" "$mandatory" "$sha" "$size")
curl -fsS -X POST -H "Authorization: Bearer $PINGO_ADMIN_TOKEN" -H 'Content-Type: application/json' -d "$body" "$PINGO_API/v1/admin/releases"
echo
