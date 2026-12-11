#!/usr/bin/env bash
# Build the zerotier-docker image with the local docker engine (Unraid).
#
# Usage:
#   ./build.sh                 # build the latest upstream stable release
#   ./build.sh 1.16.2          # build a specific version
#   FORCE=1 ./build.sh         # rebuild even if the version tag already exists
#
# Env:
#   IMAGE_NAME  image name (default: zerotier-docker)
#   LOG         log file (default: <repo>/build.log)
#
# Exit codes: 0 = built or already up to date; 1 = failure.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE_NAME="${IMAGE_NAME:-zerotier-docker}"
LOG="${LOG:-$PWD/build.log}"

log() { echo "$(date '+%F %T') $*" | tee -a "$LOG" >&2; }

# --- resolve upstream version -------------------------------------------------
if [ $# -ge 1 ] && [ -n "${1:-}" ]; then
    VERSION="${1#v}"
else
    VERSION=$(curl -fsSL --retry 3 --retry-delay 2 \
        https://api.github.com/repos/zerotier/ZeroTierOne/releases/latest \
        | jq -r .tag_name)
    VERSION="${VERSION#v}"
fi
if [ -z "$VERSION" ] || [ "$VERSION" = "null" ]; then
    log "ERROR: could not resolve upstream version"
    exit 1
fi

# --- idempotency --------------------------------------------------------------
if [ "${FORCE:-0}" != "1" ] && docker image inspect "${IMAGE_NAME}:${VERSION}" >/dev/null 2>&1; then
    log "image ${IMAGE_NAME}:${VERSION} already exists - nothing to do"
    exit 0
fi

# --- build --------------------------------------------------------------------
log "building ${IMAGE_NAME}:${VERSION} from upstream source tag ${VERSION}"
if ! docker build \
        --build-arg "ZT_VERSION=${VERSION}" \
        --label "org.opencontainers.image.version=${VERSION}" \
        -t "${IMAGE_NAME}:${VERSION}" \
        -t "${IMAGE_NAME}:latest" \
        . >>"$LOG" 2>&1; then
    log "ERROR: build failed - see ${LOG}"
    exit 1
fi

# --- smoke test: start the daemon and ask it its version ----------------------
docker rm -f zt-smoke >/dev/null 2>&1 || true
if ! docker run -d --name zt-smoke \
        --cap-add NET_ADMIN --device /dev/net/tun \
        "${IMAGE_NAME}:${VERSION}" >/dev/null 2>&1; then
    log "ERROR: smoke test - container failed to start"
    docker rm -f zt-smoke >/dev/null 2>&1 || true
    exit 1
fi
OUT=""
for _ in 1 2 3 4 5; do
    sleep 2
    OUT=$(docker exec zt-smoke zerotier-cli info 2>&1 || true)
    echo "$OUT" | grep -q " ${VERSION} " && break
done
docker rm -f zt-smoke >/dev/null 2>&1 || true

if echo "$OUT" | grep -q " ${VERSION} "; then
    log "build OK: ${IMAGE_NAME}:${VERSION} -> $(echo "$OUT" | head -1)"
else
    log "ERROR: smoke test failed (zerotier-cli info): ${OUT:-no output}"
    exit 1
fi
