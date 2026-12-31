# Building from source

**English** · [Русский](ru/building.md) · [简体中文](zh/building.md) · [日本語](ja/building.md)

← [Manual](README.md)

## Requirements

- Apple Silicon Mac running **macOS 27 or newer** (the launcher and KosmicKrisp target Metal 4 /
  macOS 27; `build.sh` refuses older hosts unless `STEAMAC_IGNORE_MACOS=1` is set for development).
- Xcode (full installation, including the Metal toolchain; `xcodebuild -downloadComponent
  MetalToolchain` if needed), Homebrew, Rust (`rustup`).
- Homebrew packages used by the build: `meson ninja pkg-config xz sshpass go` (plus `cmake`,
  `lld` and `pkgconf`/other dependencies installed by the individual component scripts).
- For the guest image: Docker/OrbStack with arm64 containers (or Apple's `container` CLI) and
  roughly 60+ GiB free for the sparse disk images and kernel/rootfs build volume.
- For DXMT x86-64 PE builds: Rosetta (`softwareupdate --install-rosetta`) and a `linux/amd64`
  Docker container.
- Optional GPTK/Neptune: Apple's `D3DMetal.framework` and `DXIL` DLLs are only needed for the
  optional GPTK path, not for the default build.

Everything is written under `work/` (ignored by git).

## Top-level build

```sh
./build.sh            # host stack, guest kernel, Debian rootfs + disk image
./build.sh host       # macOS side only
./build.sh guest      # guest side only (kernel + Debian rootfs/disk)
./build.sh guest-artifacts  # guest artifacts for packaging
./build.sh dxmt       # DXMT/wmtr host executor + guest payloads
./build.sh d3dmetal   # Neptune/D3DMetal adapter + payload
```

`build.sh` is the entry point; individual scripts below can be rerun independently.

### Host (macOS)

```sh
host/kosmickrisp/build.sh        # KosmicKrisp (the only host Vulkan driver)
host/libepoxy/build.sh           # libepoxy 1.5.10
host/virglrenderer/build.sh --neptune
host/virglrenderer/build-neptune-d3dmetal.sh
host/libkrun/build.sh
host/shader-store/build.sh
host/dxmt/build.sh               # DXMT host executor + PE/unix payloads
host/launcher/build.sh           # work/out/steamac-vm + FX Steam Launcher.app
```

`host/dxmt/build.sh` steps:

```sh
host/dxmt/build.sh fetch llvm native host pe client payload
# optional ARM64EC (native Proton 11) payloads:
host/dxmt/build.sh pe-arm64ec client-arm64 payload-arm64ec
```

`fetch` applies pinned DXMT/DirectX-header patches; `llvm` builds static LLVM 15; `native`
builds airconv; `host` builds/tests `libwmtr_host.dylib`; `pe` cross-builds D3D DLLs; `client`
builds `winemetal.so` in Linux Docker; `payload` stages `work/out/dxmt/{x86_64-windows,
x86_64-unix}` (and `aarch64-*` for ARM64EC). The guest payload is copied into the Debian rootfs
by `scripts/debian/in-container.sh`.

The launcher build takes libkrun headers/library from `KRUN_PREFIX` (default `work/out/host`) and
writes `work/out/steamac-vm` plus `work/out/FX Steam Launcher.app`. `host/launcher/bundle.sh`
checks guest artifact receipts before packaging; because guest assets are no longer bundled in
the app/DMG, the app downloads `Image`, `debian-rootfs.img` and checksums from the fork's GitHub
Releases at runtime (`GuestAssets.swift`).

### Guest kernel

```sh
guest/kernel/build.sh           # work/out/Image, work/out/kernel.config
guest/kernel/build.sh clean     # drop the Docker kernel build volume
sh guest/kernel/check-config.sh guest/kernel/config-steamac
```

The kernel is Linux 7.2.9 with the config in `guest/kernel/config/00-base-libkrunfw-aarch64.config`
+ `20-steamac.config`, generated into `guest/kernel/config-steamac`. It builds built-in drivers
only (`CONFIG_MODULES=n`), with virtio-gpu, ext4, virtio-net, virtio-snd, uinput/hidraw/
hid-playstation, Apple TSO, ALSA virtio fixes, VRR, adaptive idle polling, zram LZ4 (default
compression) and LRU generation. `guest/kernel/smoke-test.sh` can boot it under QEMU.

### Debian rootfs and disk

```sh
scripts/debian/build.sh         # work/out/debian-rootfs.img + work/out/debian.img
scripts/debian/build-mesa.sh    # Mesa Venus + zink (needs Docker; also used by CI)
```

`scripts/debian/build.sh` runs `scripts/debian/in-container.sh` in an arm64 Debian trixie
container (Docker or Apple `container`; `STEAMAC_RUNNER=container|docker`). It installs the
package list from `scripts/debian/config.env` (kept minimal: systemd, gamescope from
`trixie-backports` contrib, Xwayland, PipeWire/WirePlumber, SSH, Steam runtime libs, legacy
`sway` fallback, and build tools `clang cmake ninja-build lld git pkg-config` for FEX),
applies `guest/debian/overlay`, installs the helper scripts/units from
`guest/layer/usr`, adds the Venus Mesa tree and DXMT payload when available, then writes:

- `work/out/debian-rootfs.img` — ext4 rootfs for p1 (3 GiB), used to create/re-image disks;
- `work/out/debian.img` — sparse GPT disk with p1 `rootfs` + p2 `home` (size via `HOME_SIZE_GIB`,
  default 64 GiB). `scripts/debian/make-disk.py` writes the GPT without loop devices.

The home partition is formatted and populated on first boot by `steamac-prepare-home.service`.

### Running

```sh
./run.sh          # boots work/out/debian.img with work/out/Image
work/out/steamac-vm --help
```

`./run.sh` passes extra arguments to `steamac-vm`; the launcher can also create a fresh disk
(`--create-disk PATH [--rootfs IMAGE] [--home-gib N]`) or re-image p1 from a rootfs
(`--reimage-rootfs DISK [--rootfs IMAGE]`). Default console is `hvc0`; SSH is enabled in the dev
launcher (`ssh -p 2222 steam@127.0.0.1`, default password `steam`; the release app generates a
per-disk password and stores it in the Keychain).

Useful debug flags include `--perf-stats`, `--log FILE`, `--frame-dump PNG`, `--no-net`,
`--no-sound`, `--headless`, `--control-fifo PATH`, `--selftest-*`, and `--gptk PATH`.

## Tests and checks

Run the checks relevant to your change:

```sh
python3 scripts/test/gamescope-session.py
python3 scripts/test/audio-layout.py
python3 scripts/test/steam-title-defaults.py
python3 scripts/test/steam-compat-default.py
python3 scripts/test/mac-clock-format.py
# other scripts in scripts/test/*.py and *.sh
sh guest/kernel/check-config.sh guest/kernel/config-steamac
python3 host/launcher/l10n.py check
(cd guest/progress-agent && cargo check --target aarch64-unknown-linux-musl)
```

Launcher self-tests run without a VM, for example:

```sh
work/out/steamac-vm --selftest-display --headless
work/out/steamac-vm --selftest-settings --selftest-out DIR
work/out/steamac-vm --selftest-overlay --selftest-out DIR
work/out/steamac-vm --selftest-pill --selftest-out DIR
work/out/steamac-vm --selftest-remote-play
work/out/steamac-vm --selftest-stream
```

With a booted VM, `--input-selftest`, `--resize-selftest`, `--frame-dump` and `--control-fifo`
exercise real guest interaction. Keep new UI strings translated in `Localizable.xcstrings`:
`host/launcher/l10n.py sync` updates the catalog and `check --strict` requires complete
translations (Russian/Simplified Chinese in releases; Japanese is maintained in this fork).

## CI and releases

GitHub Actions workflows:

- `.github/workflows/release.yml` — detects changed areas (Mesa, DXMT, kernel, Debian/guest),
  builds the Debian Mesa tree, DXMT payloads (x86-64 + ARM64EC), guest kernel and Debian disk,
  then publishes a GitHub Release (prerelease `nightly-<UTC timestamp>` or a pushed `v*` tag) with
  `Image.gz`, `debian-rootfs.img.gz`, `debian.img.tar.gz`, `mesa-debian.tar.gz`,
  `dxmt-payload.tar.gz` and `SHA256SUMS`. After the release job it dispatches the host workflow
  with the release tag.
- `.github/workflows/host.yml` — builds the macOS host app, makes an ad-hoc DMG
  (`host/launcher/dist.sh --adhoc`) and uploads it to the given release (or the newest existing
  release when run manually). Guest assets are not bundled; the launcher downloads them from the
  newest release carrying `Image.gz`, `debian-rootfs.img.gz` and `SHA256SUMS` into
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`.

For a local release, `host/launcher/dist.sh` can produce a signed/notarized DMG if the required
Keychain profile is configured (`--no-notarize` / `--adhoc` for local checks); `scripts/gpl-sources.sh`
produces the GPL/LGPL source archive. Guest assets must be attached from a release build or
built locally with `./build.sh`.

## Notes

- VR host/guest implementation is not present yet; only interface headers exist, so there is no
  VR build step.
- EAC/FEX-EAC builds happen inside the guest at runtime (`steam-fex-eac build` uses the guest's
  `clang`/`cmake`/`ninja`/`lld`/`git` from the package list); building patched FEX is not part of
  the host build.
- Rotating or editing guest inputs invalidates build receipts; rerun the affected artifact step.
