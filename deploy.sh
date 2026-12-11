#!/usr/bin/env bash
# Deploy a locally built zerotier-docker image to the VyOS router's zt1
# container over SSH (no registry, no tokens).
#
#   ./deploy.sh 1.16.2     # push a specific local version to the router
#
# What it does:
#   1. streams the image to the router:  docker save | ssh vyos podman load
#   2. retags it on the router as localhost/zerotier-docker:stable
#      (the versioned tag stays for rollback)
#   3. restarts the VyOS container unit and verifies the reported version
#   4. if the new image doesn't come up, retags :stable back to the previous
#      image and restarts again (auto-rollback)
#
# One-time VyOS prerequisite (config mode + commit):
#   set container name zt1 image 'localhost/zerotier-docker:stable'
# deploy.sh aborts with instructions if the router is not configured for it.
#
# Env: IMAGE_NAME (default zerotier-docker), ROUTER (default ssh alias "vyos")
set -euo pipefail
cd "$(dirname "$0")"

IMAGE_NAME="${IMAGE_NAME:-zerotier-docker}"
ROUTER="${ROUTER:-vyos}"
STABLE_REF="localhost/zerotier-docker:stable"
WANT="${1:-latest}"

docker image inspect "${IMAGE_NAME}:${WANT}" >/dev/null 2>&1 \
    || { echo "ERROR: image ${IMAGE_NAME}:${WANT} not found locally"; exit 1; }
WANT_VERSION=$(docker inspect --format '{{ index .Config.Labels "org.opencontainers.image.version" }}' "${IMAGE_NAME}:${WANT}" 2>/dev/null || true)
[ -n "$WANT_VERSION" ] || { echo "ERROR: image has no version label"; exit 1; }

# --- one-time config check ----------------------------------------------------
CONF_IMAGE=$(ssh "$ROUTER" "sudo -n /opt/vyatta/sbin/vyatta-cfg-cmd-wrapper show 2>/dev/null" 2>/dev/null | grep -o "container name zt1 image '[^']*'" | head -1 || true)
if ! echo "$CONF_IMAGE" | grep -q "${STABLE_REF}"; then
    cat <<EOF
ERROR: router zt1 is not configured for ${STABLE_REF} (found: ${CONF_IMAGE:-unknown}).

Run once in VyOS config mode, then commit+save:
  set container name zt1 image '${STABLE_REF}'
After the commit, re-run this deploy (the old official image stays on the
router as the rollback target for this first switch).
EOF
    exit 2
fi

# --- what is running now (rollback target) ------------------------------------
PREV_ID=$(ssh "$ROUTER" "sudo -n podman inspect zt1 --format '{{.Image}}' 2>/dev/null" || true)
echo "current image id on router: ${PREV_ID:-none}"

# --- ship the image -----------------------------------------------------------
echo "streaming ${IMAGE_NAME}:${WANT} (version ${WANT_VERSION}) to ${ROUTER} ..."
docker save "${IMAGE_NAME}:${WANT}" | gzip -1 | ssh "$ROUTER" "gunzip | sudo -n podman load"
ssh "$ROUTER" "sudo -n podman tag '${IMAGE_NAME}:${WANT}' '${STABLE_REF}'"

# --- restart + verify ---------------------------------------------------------
echo "restarting zt1 ..."
ssh "$ROUTER" "sudo -n systemctl restart vyos-container-zt1"

OK=0
OUT=""
for _ in 1 2 3 4 5 6 7 8; do
    sleep 2
    OUT=$(ssh "$ROUTER" "sudo -n podman exec zt1 zerotier-cli info 2>&1" || true)
    echo "$OUT" | grep -q " ${WANT_VERSION} " && { OK=1; break; }
done

if [ "$OK" = 1 ]; then
    echo "deploy OK: zt1 now reports: ${OUT}"
    exit 0
fi

# --- rollback -----------------------------------------------------------------
echo "ERROR: zt1 did not report version ${WANT_VERSION} (got: ${OUT:-no response})"
if [ -n "${PREV_ID:-}" ]; then
    echo "ROLLBACK: retagging ${STABLE_REF} -> ${PREV_ID} and restarting"
    ssh "$ROUTER" "sudo -n podman tag '${PREV_ID}' '${STABLE_REF}' && sudo -n systemctl restart vyos-container-zt1"
    sleep 6
    echo "after rollback: $(ssh "$ROUTER" "sudo -n podman exec zt1 zerotier-cli info 2>&1" || true)"
else
    echo "no previous image captured - manual intervention required"
fi
exit 1
