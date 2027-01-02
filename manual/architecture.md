# How it works

**English** · [日本語](ja/architecture.md)

← [Manual](README.md)

`steamac-debian` boots a minimal Debian trixie guest on Apple Silicon and starts Valve's ARM64
Steam client directly in Steam Big Picture under a `gamescope` DRM session. SteamOS boots only after
**Start SteamOS** is pressed in the launcher's Start window. The host requires macOS 27 or newer and
uses KosmicKrisp (Metal 4) as its only host Vulkan driver. DXMT is the default Windows-game path.

| Directory | Contents |
|---|---|
| `host/kosmickrisp/` | KosmicKrisp (Mesa 26.3.2 @ `959338a` plus patches), built without LLVM at runtime, `-Db_ndebug=true`; macOS 26+ / 27+ only |
| `host/libepoxy/` | libepoxy 1.5.10, built from pinned sources for macOS 15.0 |
| `host/virglrenderer/` | virglrenderer with Venus, blob scanout, shared memory and KosmicKrisp integration patches; opens the Vulkan driver at runtime (`VKR_VULKAN_DRIVER`) |
| `host/libkrun/` | libkrun v2.0.0 and rutabaga_gfx with SteamAC patches (macOS guest memory, blob scanout, display resize, CoreAudio, pause/resume, wmtr) |
| `host/dxmt/`, `wmtr/` | Pinned DXMT + patches, static LLVM 15, airconv, x86-64 and ARM64EC payloads; `wmtr` is the winemetal remoting layer (`libwmtr_host.dylib` inside the VM process, guest `winemetal.so` over virtio-gpu) |
| `host/shader-store/` | Shader disk cache helper used by the host graphics stack |
| `host/launcher/` | `steamac-vm` (Swift/AppKit): Start window, Metal window, MetalFX super resolution, optional frame generation, render scale, DXMT frame cap, boot/shutdown overlay, input/controllers (uinput/HID passthrough), audio, clipboard, browser-link forwarding, shared folder, network, SSH, suspend, settings |
| `host/vrhost/` | Only `include/vrlink.h` (interface header). The VR host implementation is not part of this fork yet. |
| `guest/kernel/` | Linux 7.2.9, everything built in (`CONFIG_MODULES=n`), 4K pages, Apple TSO for FEX, uinput/hidraw/hid-playstation, virtio-snd fixes, adaptive idle polling; config in `config/` and generated `config-steamac` |
| `guest/debian/` | Debian trixie minimal overlay: `gamescope` DRM session (`gamescope-session`, `gamescope-onready`, `gamescope-cleanup`, cursor assets), autologin, `steamac-session`, `steamac-steam`, `steamac-steam-bootstrap`, `steamac-prepare-home`, `steamac-mount-share`, `steamac-swap`, `steamac-open-url`/`xdg-open` browser forwarding, networkd/SSH/swap/share units, PipeWire microphone rule, sysctl/THP tuning, `steamac-ge-proton` |
| `guest/layer/` | Guest helper scripts and units baked into the Debian rootfs: `steam-*` hooks, `steam-title-defaults`, `steam-fex-eac`, `eac-launch`, `fex-eac/` (prebuilt runtime install scripts), `doom-eternal`, `audio-layout`, `mac-clock-format`, `steam.service` / `gamescope-session` user units, progress agent units |
| `guest/mesa/` | Venus/zink Mesa ICDs for aarch64 and x86_64/i386; local Venus/zink patches in `patches/` (0003–0010) |
| `guest/progress-agent/` | Rust `fx-progress-agent`: `fx.progress` progress/session protocol, clipboard, gamepad HID, sleep/wake, clock sync, memory reclaim |
| `guest/vr/` | Only `include/steamac_vr_guest.h` (interface header); no VR runtime is included yet. |
| `scripts/debian/` | Builds the Debian rootfs and GPT disk with Docker/Apple `container`; `config.env` holds packages and image settings |
| `scripts/test/` | Host-side checks for guest helpers (title defaults, audio layout, DXMT tools, clock format, HID, Remote Play, etc.) |

## Boot and session

The launcher starts libkrun with the raw arm64 `Image` (no initramfs) and one GPT disk image:

- `p1 rootfs` (ext4, label `rootfs`): Debian trixie minimal, the guest helper layer, Mesa Venus/zink,
  DXMT payload. The launcher can re-image p1 from the latest
  `debian-rootfs.img` while preserving `p2` (running SteamOS shuts down, updates and restarts;
  before Start, Settings updates the disk in place).
- `p2 home` (ext4, label `home`): Steam installation, games and user data; grown on boot.

The kernel command line includes `root=PARTLABEL=rootfs rw rootwait`, the tuned defaults
`virtio_snd.msg_timeout_ms=10000 idle_poll_us=200 audit=0 zswap.enabled=0`, and
`steamac.*` settings (`steamac.ssh`, `steamac.steam_client`, `steamac.gfx`, `steamac.gpu_mib`,
`steamac.swap_mib`, `steamac.fex_eac`, `steamac.share`, `steamac.share_library`, `steamac.tz`,
`steamac.clock24`, cursor size). `/etc/fstab` mounts `PARTLABEL=home` at `/home` with
`x-systemd.growfs`.

`steamac-prepare-home.service` formats and populates the home partition on first boot (or when a
new empty disk is created by the launcher). `getty@tty1` autologins as `steam`; the shell runs
`steamac-session`, which starts the user `gamescope-session.target`.

Session details:

- `gamescope-session.service` (`Type=notify`) runs `/usr/lib/steamos/gamescope-session`:
  `/usr/games/gamescope --backend drm --steam --keep-alive --xwayland-count 2 ... -- /usr/lib/steamos/gamescope-onready`.
  Gamescope owns the virtio-gpu KMS device; its output uses the connector's preferred mode
  (the launcher's window/display size), with Steam on Xwayland `:0` and games on `:1`.
- `gamescope-onready` exports `DISPLAY=:0`, `GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`,
  `ENABLE_GAMESCOPE_WSI=1`, `QT_QPA_PLATFORM=xcb` and `XDG_CURRENT_DESKTOP=gamescope` to the
  systemd user manager, notifies readiness, and starts `steam.service`.
- `steam.service` runs `steamac-steam`. It bootstraps Steam (`steamac-steam-bootstrap`) on first
  run, runs the pre-start hooks (`steam-profiles-wait`, `steam-share-library`, `steam-fex-eac`,
  `steam-gfx-path`, `steam-shader-defaults`, `steam-idle-screensaver`, `mac-clock-format`,
  `steam-title-defaults`), selects the client
  branch (`deck`, `deckbeta` or `frame`, with Deck QR-sign-in fallback while no account is
  remembered) and runs Steam with `-gamepadui` (and `-deckard` for Frame).
- `fx-progress-agent.service` and `fx-clipboard-agent.service` are pulled in by the session
  target and receive `DISPLAY=:0`; the clipboard agent handles both gamescope Xwayland servers.
- `/etc/steamac/gamescope-session.conf` can override `STEAMAC_GAMESCOPE_BACKEND`,
  `STEAMAC_GAMESCOPE_MANGOAPP` or `STEAMAC_GAMESCOPE_EXTRA_ARGS`.
- Desktop Mode is still absent (no Plasma or other nested desktop).

`steamac-swap.service` configures zram from `steamac.swap_mib=N` when enabled in Settings.

The guest has no browser: `/usr/local/bin/xdg-open` and `steamac-open-url` forward http/https links
over the `fx.url` virtio-console port to the launcher, which opens them in the Mac's default browser.
The Mac time zone and 12/24-hour clock format are always passed as `steamac.tz=` and
`steamac.clock24=` (unless the command line overrides them). The Mac keyboard layout is passed at
boot as `steamac.xkb=` and then follows input-source changes over fx.progress `keyboard-layout`;
the guest's `/usr/lib/steamac/steam-keyboard` applies it to gamescope's Xwayland with `setxkbmap`.

## Host display and audio path

- **Scanout**: `Renderer` uses a double-buffered scanout texture and uploads/writes on a background
  path instead of blocking the main thread on the previous command buffer. `Presenter` can skip
  scanout upload/draw while an opaque DXMT game layer covers the whole view, then catches up when
  the layer hides or before a capture (`scanoutCatchUp`). `DisplayBackend.Scanout.readyGeneration`
  coordinates the latest ready frame.
- **Present pacing**: the guest's refresh is independent of the Mac display. The launcher keeps a
  frame on screen for the whole display refreshes that fit in one guest frame (even pacing), and
  `FrameCap.swift` exports `steamac_game_present_interval` for an optional host frame cap.
  `wmtr_host.m` applies the cap with `presentDrawable:afterMinimumDuration:` on the DXMT path.
- **Render scale**: `renderScale` (25–100%) scales the guest display's pixel size; the scanout is
  upscaled to the window, optionally with MetalFX super resolution. Frame generation, when
  enabled, uses MetalFX on the presented frames.
- **Audio**: virtio-snd → CoreAudio. `audio-layout` reads the VirtIO playback/capture maps before
  WirePlumber starts and writes WirePlumber rules, including independent clocks for stereo
  playback/capture. The kernel line raises the virtio-snd control timeout to 10 s so a slow
  microphone permission/startup cannot stall PipeWire. Per-game microphone blocking uses
  `PULSE_PROP_steamac_block_record=1` and the PipeWire Pulse `block-record-stream` rule.

## DXMT, Vulkan and compatibility helpers

- **KosmicKrisp only**: MoltenVK and `--vulkan-driver moltenvk` are removed. All Vulkan work goes
  through Venus → virglrenderer → KosmicKrisp → Metal.
- **DXMT by default**: `Allow DXMT` is on by default. `steam-dxmt-tool` builds thin compatibility
  tools over installed Protons (ARM64EC over Proton 11 ARM64, x86-64 over Proton 10.0 or x86-64 Proton Experimental);
  `steam-compat-default` assigns DXMT games to the matching tool. `steam-gfx-path` restores
  Proton files in older swapped layers. D3D12 and native Vulkan remain on Venus; DXMT handles
  D3D11/D3D10. DXMT's in-process executor is not a VM security boundary.
- **Per-game GPU identity**: a profile can set `STEAMAC_GPU_VENDOR=amd|nvidia`;
  `steam-title-defaults` maps it to `DXVK_CONFIG`/`DXMT_CONFIG` `dxgi.customVendorId` /
  `customDeviceId` / `customDeviceDesc`. Mesa patch
  `0013-venus-per-game-gpu-identity.patch` makes the Venus physical device report the selected
  PCI identity to the game. Patch `0011-venus-create-devices-without-missing-raster-features.patch` and
  `/usr/lib/steamac/doom-eternal` handle DOOM Eternal's launcher/feature requests.
- **Title defaults**: `steam-title-defaults` maintains built-in launch-option entries (Dragon's
  Dogma 2, PRAGMATA, DOOM Eternal) and profile-provided environment words, preserving user edits
  in Steam and restoring previous values when a driver no longer supports a required feature.
- **EAC / FEX-EAC**: `steam-fex-eac` (also run from `steamac-steam` when experimental support is
  enabled), `eac-launch`, and the `fex-eac/` scripts unpack and install the prebuilt StonkGuy/FEX
  `eac-2611.9` payload into Steam's FEX compatibility tool. VRChat gets `eac-launch` launch options and
  stays on x86-64 Wine: `steam-compat-default` never assigns its ARM64EC DXMT tool to VRChat or other
  detected anti-cheat titles, choosing the x86-64 DXMT tool (or Proton Experimental) instead.
  `steamac-fex-watch.service` restores the patched runtime if Steam updates its FEX tool while running.
  The payload is built by GitHub Actions (`.github/workflows/fex.yml`) and shipped in the release rootfs;
  the guest has no FEX build toolchain. This is experimental and depends on Steam's FEX tool and EAC Runtime.
- **GE-Proton**: `/usr/local/bin/steamac-ge-proton` downloads the latest GE-Proton release from
  GitHub into `~/.local/share/Steam/compatibilitytools.d`.
- **zram / tuning**: `steamac-swap` configures zram with the kernel's LZ4 backend;
  `/etc/sysctl.d/90-steamac-perf.conf` and `/etc/tmpfiles.d/99-steamac-perf.conf` apply VM
  memory/THP defrag tuning.

## What is intentionally absent

Sparkle auto-update, Sentry crash reporting, problem reports, game statistics, Moonlight
streaming, GPTK/Neptune/D3DMetal, Desktop Mode/Plasma, A/B SteamOS slots and initramfs, and MoltenVK
are not part of this fork. Gamescope is the Big Picture session compositor; no Desktop Mode is
included. The VR host and guest runtime are also not implemented yet (only the shared interface
headers exist).
