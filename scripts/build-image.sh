#!/usr/bin/env bash
# Guest disk artifacts for steamac-debian: delegates to scripts/debian/build.sh
# (work/out/debian.img: GPT p1 rootfs + p2 home; work/out/debian-rootfs.img: p1 image).
# The SteamOS RAUC/desync/initramfs/erofs steps were removed in Phase 3.
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd)/debian/build.sh" "$@"
