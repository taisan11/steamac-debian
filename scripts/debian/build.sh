#!/usr/bin/env bash
# Build work/out/debian-rootfs.img (ext4, Phase 2 spike) with Apple's `container` CLI (linux/arm64).
# Needs no Docker/OrbStack; requires `container system start` once.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${STEAMAC_WORK:-$REPO/work}
. "$REPO/scripts/debian/config.env"
mkdir -p "$WORK/out" "$WORK/debian"
exec container run --rm \
    -e "HOME_SIZE_GIB=${HOME_SIZE_GIB:-64}" \
    -v "$REPO:/src:ro" \
    -v "$WORK:/work" \
    "$BUILDER_IMAGE" /src/scripts/debian/in-container.sh
