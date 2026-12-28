#!/usr/bin/env bash
# Build work/out/debian-rootfs.img (ext4, Phase 2 spike) with Apple's `container` CLI (linux/arm64).
# Needs no Docker/OrbStack; requires `container system start` once.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/../.." && pwd)
WORK=${STEAMAC_WORK:-$REPO/work}
. "$REPO/scripts/debian/config.env"
mkdir -p "$WORK/out" "$WORK/debian" "$WORK/cache/progress-agent"

# fx-progress-agent (guest agent for fx.progress/fx.pad/fx.clock/fx.clipboard/fx.sleep):
# static aarch64-unknown-linux-musl binary, cross-compiled on the Mac with rustc's bundled lld.
AGENT="$WORK/cache/progress-agent/fx-progress-agent"
if [[ ! -x "$AGENT" ]] || [[ -n "$(find "$REPO/guest/progress-agent/src" "$REPO/guest/progress-agent/Cargo.toml" -newer "$AGENT" -print -quit 2>/dev/null)" ]]; then
    rustup target add aarch64-unknown-linux-musl >/dev/null 2>&1 || true
    LLD=$(ls "$HOME"/.rustup/toolchains/*/lib/rustlib/*/bin/rust-lld 2>/dev/null | head -1)
    RUSTFLAGS="-C linker=$LLD -C linker-flavor=ld.lld" cargo build --release \
        --target aarch64-unknown-linux-musl --manifest-path "$REPO/guest/progress-agent/Cargo.toml" >/dev/null
    install -m 0755 "$REPO/guest/progress-agent/target/aarch64-unknown-linux-musl/release/fx-progress-agent" "$AGENT"
fi

RUNNER=${STEAMAC_RUNNER:-auto}
if [ "$RUNNER" = auto ]; then
    if command -v container >/dev/null 2>&1 && container system status >/dev/null 2>&1; then RUNNER=container; else RUNNER=docker; fi
fi
if [ "$RUNNER" = container ]; then
    exec container run --rm -e "HOME_SIZE_GIB=${HOME_SIZE_GIB:-64}" \
        -v "$REPO:/src:ro" -v "$WORK:/work" "$BUILDER_IMAGE" /src/scripts/debian/in-container.sh
else
    exec docker run --rm -e "HOME_SIZE_GIB=${HOME_SIZE_GIB:-64}" \
        -v "$REPO:/src:ro" -v "$WORK:/work" "$BUILDER_IMAGE" /src/scripts/debian/in-container.sh
fi
