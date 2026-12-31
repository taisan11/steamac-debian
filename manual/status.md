# Status and limitations

**English** · [Русский](ru/status.md) · [简体中文](zh/status.md) · [日本語](ja/status.md)

← [Manual](README.md)

## Status

**Working / verified by the fork's build and tests**

- The fork builds and publishes a Debian trixie minimal guest: minimized Linux 7.2.9 `Image`
  (`CONFIG_MODULES=n`), `debian-rootfs.img` (ext4 rootfs with Mesa Venus/zink, DXMT payload,
  guest helpers and build tools) and a sparse GPT disk (`p1 rootfs` + `p2 home`).
- The guest kernel configuration check passes (234 checks); the kernel now includes zram LZ4
  backend/default, LRU generation and the earlier virtio/Tso/ALSA/VRR/idle-polling patches.
- The macOS host app builds with KosmicKrisp (MoltenVK removed), libkrun, virglrenderer,
  DXMT/wmtr and the Swift launcher; the ad-hoc DMG is built by the host workflow and attached to
  a GitHub Release.
- Guest helper suites pass locally: `audio-layout`, `steam-title-defaults` (17 tests),
  `steam-compat-default` (19 tests), `mac-clock-format` (6 tests), plus shell/Python syntax
  checks and `cargo check` for `guest/progress-agent`.
- The launcher's Swift build and `--selftest-settings`-style self-checks include the new frame-cap
  self-check; the Python helpers and release assets are verified during CI.

**Experimental / needs runtime verification**

- **New display path changes**: double-buffered asynchronous scanout upload, skipping scanout
  under an opaque DXMT layer with catch-up, and `DisplayBackend.readyGeneration`.
- **DXMT host frame cap / background frame limiting** (`FrameCap.swift`,
  `presentDrawable:afterMinimumDuration:` in `wmtr_host.m`) and **render scale** (25–100%).
- **Audio layout for stereo independent clocks** and per-game microphone disabling via PipeWire
  `block-record-stream` (script tests pass; end-to-end guest audio needs a VM run).
- **Per-game GPU identity** and DOOM Eternal helpers: Mesa patches 0009/0010 are included but
  must be built into the Debian Mesa and verified in-game.
- **EAC / FEX-EAC**: `steam-fex-eac`, `eac-launch`, `fex-eac/` build/install scripts and the
  `steamac-fex-build.service` unit are adapted from StonkGuy/steamac. Building patched FEX inside
  the guest and launching an EAC-protected game (for example VRChat) have not been verified in
  this fork. The EAC/FEX path also requires Proton Experimental and Proton EasyAntiCheat Runtime
  installed in Steam.
- **GE-Proton helper** (`steamac-ge-proton`): Python syntax is checked; the download/install flow
  has not been end-to-end verified against the current GitHub release assets.
- **zram LZ4 + sysctl/THP tuning**: kernel config and script installation are checked; runtime
  swap/zram behavior on a Debian VM should be tested.
- **VR**: not implemented in this fork. Only `host/vrhost/include/vrlink.h` and
  `guest/vr/include/steamac_vr_guest.h` exist; there is no VR host, guest runtime, Proton
  `vrclient` patch, payload or UI. VR games and SteamVR are not supported.

## Limitations

- **KosmicKrisp only, macOS 27+**: MoltenVK is removed; the launcher and guest require a Mac on
  macOS 27 or newer (host build on older macOS is refused unless explicitly overridden for
  development).
- **No Desktop Mode**: there is no Plasma or general desktop session. The guest runs Steam Big
  Picture under `gamescope` (DRM backend, `--steam` integration) with Xwayland; the legacy `sway`
  session is only a `steamac.session=sway` fallback.
- **Gamescope runtime**: the gamescope 3.16.22 arm64 package from trixie-backports contrib and
  the Debian session wiring are covered by script tests and image builds; the full Big Picture
  session, overlays and DXMT/gamescope interaction still need end-to-end verification on a Mac.
- **DXMT security**: while DXMT/wmtr is enabled (the default), guest programs can execute code in
  the VM process on the Mac with your user's rights. It is not a VM security boundary; use it
  only with trusted guest software. DXMT still has compatibility gaps (for example no stream
  output) and expects shader compilation on first use.
- **Anti-cheat**: most anti-cheat systems that block VMs will not work. EAC on ARM64 is
  experimental and depends on the patched FEX compat tool; other kernel anti-cheat systems are
  unsupported.
- **D3D12 / shader model**: vkd3d-proton on Metal is limited by Apple GPU features (for example
  shader model 6.0 generally, or 6.6 only through explicit overrides such as the built-in title
  defaults; no native Vulkan sparse 3D textures). First-time shader compilation causes stutter.
- **Audio**: virtio-snd → CoreAudio; channel maps are fixed for a boot and up to 12 channels are
  exposed when CoreAudio reports a speaker layout. There is no Dolby Atmos encoding. 5.1.2 was
  tested on hardware in upstream work; 7.1.4 is covered only by mapping tests.
- **Shared folder**: virtio-fs does not confine the guest to the shared directory; root in the
  guest can reach files your Mac user can read. Keep sharing off unless needed.
- **Manual updates only**: there is no Sparkle auto-update and guest rootfs updates are manual
  via Settings → Advanced → **Update rootfs…** (p1 re-imaged; home preserved). Crash reporting,
  Sentry, game statistics and automatic update checks are absent; **Report a Problem** saves a
  local folder.
- **VR**: unsupported (see above).
- **Not everything built in CI is boot-tested**: CI builds artifacts and runs host-side checks;
  validating a new Debian disk end-to-end and the experimental helpers requires booting the VM
  and running the relevant game/scenario.
