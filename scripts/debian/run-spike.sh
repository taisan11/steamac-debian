#!/usr/bin/env bash
# Phase 2 spike: boot work/out/debian-rootfs.img directly as /dev/vda (no initramfs, single ext4)
# with the existing launcher binary. Uses the installed FX Steam Launcher app's steamac-vm/gvproxy
# and kernel Image unless STEAMAC_VM / STEAMAC_GVPROXY / STEAMAC_KERNEL are set.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
OUT=${STEAMAC_OUT:-$REPO/work/out}
APP=${STEAMAC_APP:-"/Applications/FX Steam Launcher.app/Contents"}
if [[ ! -x "$APP/MacOS/steamac-vm" ]]; then
    APP="$REPO/work/cache/upstream-app/FX Steam Launcher.app/Contents"
fi
VM=${STEAMAC_VM:-"$APP/MacOS/steamac-vm"}
GVPROXY=${STEAMAC_GVPROXY:-"$APP/Resources/gvproxy"}
KERNEL=${STEAMAC_KERNEL:-"$OUT/Image"}
DISK=${STEAMAC_DISK:-"$OUT/debian.img"}
SSH_PORT=${STEAMAC_SSH_PORT:-2222}
CMDLINE=${STEAMAC_CMDLINE:-"console=hvc0 root=PARTLABEL=rootfs rw rootwait"}

exec "$VM" \
    --kernel "$KERNEL" \
    --cmdline "$CMDLINE" \
    --disk "$DISK" \
    --gvproxy "$GVPROXY" \
    --ssh-port "$SSH_PORT" \
    --mem "${STEAMAC_MEM:-8192}" \
    --cpus "${STEAMAC_CPUS:-4}" \
    --display "${STEAMAC_DISPLAY:-1280x800}" \
    --no-share --no-share-library \
    --vulkan-driver kosmickrisp \
    --no-crash-reports \
    "$@"
