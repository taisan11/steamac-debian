#!/usr/bin/env bash
# Build the Debian aarch64 Venus (virtio) Vulkan ICD and zink GL stack from the pinned Mesa
# source + guest/mesa/patches, in an arm64 Debian trixie container (Apple `container` CLI).
# Output: work/out/mesa-debian/usr/{lib,share} laid out like the guest /usr overlay
# (libdir=lib: libvulkan_virtio.so, libgallium-*.so, libEGL_mesa, libGLX_mesa, libgbm,
#  dri/zink_dri.so, gbm/dri_gbm.so, vulkan/icd.d, glvnd/egl_vendor.d, drirc.d).
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${STEAMAC_WORK:-$REPO/work}
. "$REPO/scripts/debian/config.env"
mkdir -p "$WORK/out" "$WORK/mesa-debian"
RUNNER=${STEAMAC_RUNNER:-auto}
if [ "$RUNNER" = auto ]; then
    if command -v container >/dev/null 2>&1 && container system status >/dev/null 2>&1; then RUNNER=container; else RUNNER=docker; fi
fi
if [ "$RUNNER" = container ]; then
    exec container run --rm -m 8G -c 6 -v "$REPO:/src:ro" -v "$WORK:/work" \
        "$BUILDER_IMAGE_DEBIAN" /src/scripts/debian/mesa-in-container.sh
else
    exec docker run --rm --memory=8g --cpus=6 -v "$REPO:/src:ro" -v "$WORK:/work" \
        "$BUILDER_IMAGE_DEBIAN" /src/scripts/debian/mesa-in-container.sh
fi
