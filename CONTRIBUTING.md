# Contributing

Thanks for helping. `steamac-debian` is a fork of [fxgl/steamac](https://github.com/fxgl/steamac)
that runs a minimal Debian trixie guest with a `gamescope` DRM session (legacy `sway` fallback)
and keeps KosmicKrisp + DXMT (no MoltenVK, Sparkle, Sentry, game statistics or Desktop Mode). Contributions, game reports and translations
are welcome.

- [Report a problem](#report-a-problem)
- [Build and run](#build-and-run)
- [Test](#test)
- [Documentation and translations](#documentation-and-translations)
- [Where things live](#where-things-live)
- [Pull requests](#pull-requests)
- [License](#license)

## Report a problem

Use **Help → Report a Problem…** in the launcher (also in Settings → General, the stall card and
the unexpected-exit window). The report is **saved locally**; the app uploads nothing. Attach the
report folder to a GitHub issue on this fork when you want to share it. What it contains is
described in [Report a Problem](manual/report-a-problem.md).

Open an issue on `taisan11/steamac-debian` with:

- launcher version and Mac (chip, RAM, macOS version);
- whether DXMT (default) or Vulkan/GPTK was used, and the per-game profile;
- what you did, what you expected and what happened;
- the game name and Steam App ID, if a game is involved.

When a Windows game fails, set its Steam launch options to `PROTON_LOG=1 %command%`, reproduce the
problem once, and attach the resulting report/logs. Remember that these are local files.

## Build and run

Requirements are described in [Building from source](manual/building.md): Apple Silicon Mac,
macOS 27+, Xcode, Homebrew, Rust, and Docker/OrbStack or Apple `container` for guest builds.
Rosetta and a `linux/amd64` Docker container are needed for x86-64 DXMT payloads.

```sh
./build.sh          # host stack, guest kernel, Debian rootfs + disk image
./build.sh host     # macOS side only
./build.sh guest    # guest side only (kernel + Debian rootfs/disk)
./build.sh dxmt     # DXMT host executor and guest payloads
./run.sh            # boot the Debian guest in a window
```

Everything is built into `work/` (ignored by git). See
[Building from source](manual/building.md) for the individual host/kernel/Mesa/Debian steps, build
receipts, diagnostics and CI release workflow.

## Test

Pick the checks that cover your change.

**Guest helper scripts.** `scripts/test/` holds host-side checks that run the real guest scripts
against fixtures, for example:

```sh
python3 scripts/test/gamescope-session.py
python3 scripts/test/audio-layout.py
python3 scripts/test/steam-title-defaults.py
python3 scripts/test/steam-compat-default.py
python3 scripts/test/mac-clock-format.py
```

**Kernel.** `sh guest/kernel/check-config.sh guest/kernel/config-steamac` validates the generated
configuration; `guest/kernel/smoke-test.sh` boots it under QEMU.

**Launcher self-tests** (no VM needed): `--selftest-display`, `--selftest-settings`,
`--selftest-overlay`, `--selftest-pill`, `--selftest-stall`, `--selftest-remote-play`,
`--selftest-stream`, `--selftest-metal-cache`, `--selftest-pointer`; with a VM, `--input-selftest`,
`--resize-selftest`, `--frame-dump` and `--control-fifo`.

**Build health.** `host/launcher/build.sh` (or `swift build` as in the manual),
`python3 host/launcher/l10n.py check`, and
`(cd guest/progress-agent && cargo check --target aarch64-unknown-linux-musl)`.

State the Mac, macOS version, graphics path, and the games/scenarios you ran. For new features or
experimental helpers, say explicitly what was only unit/build-tested and what was booted in a VM.

## Documentation and translations

Every language keeps the same manual files and sections:

| What | Languages | Files |
|---|---|---|
| README | English, Japanese, Russian, Simplified Chinese | `README.md`, `README.ja.md`, `README.ru.md`, `README.zh.md` |
| Manual | English, Japanese, Russian, Simplified Chinese | `manual/`, `manual/ja/`, `manual/ru/`, `manual/zh/` |
| Launcher UI | English source; Russian, Simplified Chinese required for release; Japanese maintained in this fork | `host/launcher/Localizable.xcstrings`, `host/launcher/InfoPlist.xcstrings` |
| Website | English/Japanese lean fork page | `docs/index.html` |

If you change behavior, update the English manual and `README.md`, and translate the change to the
other languages where possible (or say which translations are still needed in the pull request).
For new Swift UI strings, run `python3 host/launcher/l10n.py sync` and translate the added keys;
`host/launcher/l10n.py check --strict` must pass for Russian and Simplified Chinese before release.
`docs/index.html` is a static fork landing page; keep it in sync with the feature list and links.

## Where things live

| Directory | What it is |
|---|---|
| `host/launcher/` | Swift/AppKit launcher (`steamac-vm`), settings window, display/audio/input, guest assets downloader |
| `host/kosmickrisp/` | KosmicKrisp Mesa-on-Metal host driver (only host Vulkan driver) |
| `host/virglrenderer/` | Venus on the host + Neptune/D3DMetal adapter |
| `host/libkrun/` | VMM and rutabaga_gfx with SteamAC patches |
| `host/libepoxy/`, `host/shader-store/` | Support libraries |
| `host/dxmt/`, `wmtr/` | DXMT D3D11/D3D10 on Metal, winemetal remoting / `libwmtr_host.dylib` |
| `guest/kernel/` | Linux 7.2.9 minimal guest kernel, config and patches |
| `guest/debian/`, `guest/layer/`, `guest/progress-agent/` | Debian guest overlay, guest helper scripts/units, Rust virtio-console agent |
| `guest/mesa/`, `guest/neptune/` | Guest Venus/zink ICD build and optional Neptune/GPTK components |
| `scripts/debian/`, `scripts/test/` | Debian rootfs/disk build and host-side guest helper tests |
| `manual/`, `docs/` | User manual translations and static landing page |

Each component and its patches are summarized in [How it works](manual/architecture.md).

## Pull requests

1. Branch from `main` of `taisan11/steamac-debian` (or open an issue first for large changes).
2. Keep one topic per PR and one logical change per commit; keep unrelated changes separate.
3. Update docs/translations and tests with the code.
4. Describe how you tested it (Mac, macOS, graphics path, games/scripts) and call out anything
   that is still experimental or unverified.
5. Do not include Sparkle, Sentry, game statistics, Desktop Mode/Plasma, MoltenVK, or
   large vendored payloads without prior discussion — the fork is deliberately lean.

Commit subjects follow the area style used in the history, e.g.
`launcher: …`, `guest: …`, `kernel: …`, `docs: …`, `DXMT: …`, `KosmicKrisp: …`.

## License

By contributing you agree that your contribution is licensed under the license applicable to the
part of the project it changes: Apache-2.0 by default; GPL-2.0-only for Linux kernel patches and
configuration (`guest/kernel/patches/`, `guest/kernel/config/`, `guest/kernel/config-steamac`);
MIT for Mesa/virglrenderer patches (`guest/mesa/`, `host/virglrenderer/patches/`) and adapted
guest helper scripts; LGPL-2.1-or-later for DXMT patches (`host/dxmt/patches/`); BSD-3-Clause for
`wmtr/`. See [NOTICE](NOTICE) and [LICENSES/](LICENSES/).

If you add third-party files (vendored code, fonts, images), add them to `NOTICE` with their
license and put the license text in `LICENSES/` if it is not there yet.
