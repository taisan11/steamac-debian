#!/usr/bin/env bash
# Build everything steamac-debian needs, in dependency order. Each step is idempotent and can be
# re-run on its own. Needs: macOS 27+ on Apple silicon, Xcode, Homebrew, rustup, OrbStack
# (or another Docker with arm64 + privileged containers).
#
#   ./build.sh            host stack, guest kernel, guest Venus Mesa, disk image
#   ./build.sh host       only the macOS side (KosmicKrisp, libepoxy, virglrenderer, D3DMetal worker
#                         and adapter, DXMT host executor + guest payload, libkrun, launcher)
#   ./build.sh guest      only the guest side (kernel, Debian rootfs + disk)
#   ./build.sh guest-artifacts  guest artifacts for packaging (kernel + Debian disk/rootfs)
#   ./build.sh dxmt       DXMT host executor + guest dlls/unixlib (requires Rosetta and linux/amd64 Docker)
#   ./build.sh d3dmetal   D3DMetal renderer, adapter and Neptune payload (local GPTK tool with DXIL validators)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

renderer() {
    host/virglrenderer/build.sh --neptune
    host/virglrenderer/build-neptune-d3dmetal.sh
}

host() {
    # KosmicKrisp is the only host Vulkan driver (Metal 4, macOS 27+).
    if (($(sw_vers -productVersion | cut -d. -f1) < 27)); then
        if [[ "${STEAMAC_IGNORE_MACOS:-}" == 1 ]]; then
            echo "warning: building on macOS < 27 (STEAMAC_IGNORE_MACOS=1); KosmicKrisp may not build" >&2
        else
            echo "steamac-debian needs macOS 27 or newer" >&2
            exit 1
        fi
    fi
    host/kosmickrisp/build.sh
    host/libepoxy/build.sh
    renderer
    host/libkrun/build.sh
    host/shader-store/build.sh
    # DXMT is the default graphics path: built with the host stack. The guest unixlib of its payload
    # is cross-built in a linux/amd64 Docker container (client + payload steps); without Docker the
    # host executor, PE dlls and tests still build, which is all the macOS app needs.
    if command -v docker >/dev/null 2>&1; then
        host/dxmt/build.sh
    else
        echo "warning: docker not found; building DXMT host executor and PE dlls only (skipping guest client/payload)" >&2
        host/dxmt/build.sh fetch llvm native host pe
    fi
    host/launcher/build.sh
}

guest_artifacts() {
    guest/kernel/build.sh
    # Debian trixie minimal rootfs + GPT disk (p1 rootfs, p2 home): work/out/debian.img and
    # work/out/debian-rootfs.img, built with Apple's `container` CLI (scripts/debian/build.sh).
    scripts/build-image.sh
}

guest() {
    guest_artifacts
}

case ${1:-all} in
    host) host ;;
    guest) guest ;;
    guest-artifacts) guest_artifacts ;;
    dxmt) host/dxmt/build.sh ;;
    d3dmetal)
        if [[ -n ${DXIL_DLL:-} || -n ${DXIL_X86:-} ]]; then
            guest/neptune/build.sh --gptk
        else
            guest/neptune/build.sh
        fi
        renderer
        ;;
    all) guest; host ;;  # Launcher packaging requires current guest artifacts.
    *) echo "usage: $0 [all|host|guest|guest-artifacts|dxmt|d3dmetal]" >&2; exit 64 ;;
esac
