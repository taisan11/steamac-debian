<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
A fork of <a href="https://github.com/fxgl/steamac">steamac</a>: a lightweight VM on Apple Silicon that boots a
minimal Debian trixie guest and starts Valve's ARM64 Steam client directly in Steam Big Picture under a <code>gamescope</code> DRM session.
Host GPU: KosmicKrisp (Metal 4) only.
</p>

<p align="center">
<a href="manual/README.md">Manual</a> · <a href="manual/ja/README.md">マニュアル (日本語)</a>
</p>

## What is different from upstream

- **KosmicKrisp only**: MoltenVK is removed. Requires **macOS 27 or newer** on Apple silicon.
- **Debian guest, Big Picture only**: Debian trixie minimal in a single rootfs + home GPT disk (ext4). No Desktop
  Mode, no Plasma, no A/B slots or initramfs. A `gamescope` DRM session (3.16.22 from trixie-backports contrib) runs
  Steam Big Picture with `--steam` integration; SteamOS boots only after pressing **Start SteamOS** in the launcher's
  Start window.
- **DXMT on by default**: Windows games use DXMT (D3D11/10 straight to Metal) unless a per-game profile selects
  Vulkan. The host executor is `wmtr` (`libwmtr_host.dylib`); DXMT is included as guest payload.
- **Lean host and kernel**: no crash reporting (Sentry), problem reports, Moonlight streaming, GPTK, game statistics
  or Sparkle/auto-update. The guest kernel is a minimized 7.2.9 build with `CONFIG_MODULES=n` and no Frame/SteamOS-only
  drivers or filesystems.
- **Modern host display path**: double-buffered scanout upload off the main thread, scanout upload skipped while an
  opaque DXMT game layer covers it, MetalFX super resolution and 2× frame generation, render scale (25–100%),
  host-side DXMT frame caps (foreground/background/hidden), and higher refresh-rate/runtime settings.
- **Guest integration**: the Mac's time zone and 12/24-hour format are always passed to the guest; the Mac's
  keyboard layout (including Japanese JIS symbols) is applied to SteamOS's Xwayland and follows input-source
  changes; http(s) links opened inside SteamOS pass through to the Mac's default browser. Noto CJK, Noto and
  Noto Color Emoji fonts are bundled.
- **Compatibility helpers**:
  - per-game GPU identity (`STEAMAC_GPU_VENDOR=amd|nvidia`, Mesa Venus patch) and per-game microphone disable;
  - DOOM Eternal launcher wrapper and `steam-title-defaults` hooks;
  - zram swap setting (default 0), using LZ4 in the kernel, plus sysctl/THP tuning;
  - EAC/FEX-EAC prebuilt runtime helper (`steam-fex-eac`, `eac-launch`, `fex-eac/` install scripts) and Experimental game support;
  - GE-Proton installer helper `steamac-ge-proton` in the guest.
- **Guest components from GitHub**: `Image`, `debian-rootfs.img` and `gvproxy` are not bundled in the app/DMG.
  The app downloads them from this fork's GitHub Releases (SHA-256 verified) into
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`. `debian-rootfs.img` is fetched only for
  installation/re-image and discarded after the disk has been created/updated.

## Requirements

- Apple silicon Mac running macOS 27 or later.
- A Steam account.
- For building from source: Xcode, Homebrew, Rust, Docker or Apple `container` (guest image build).

## Helper commands (inside the Debian guest)

- `steamac-ge-proton` — download and install the latest GE-Proton into Steam's `compatibilitytools.d`.
- `/usr/lib/steamac/steam-fex-eac status` / `/usr/lib/steamac/steam-fex-eac` — install the prebuilt patched FEX runtime or inspect its state when **Settings → Advanced
  → Experimental game support** is enabled. The payload is built by GitHub Actions and shipped in the rootfs; no guest build tools are installed.
- `steam-title-defaults`, `steam-dxmt-tool`, `steam-compat-default`, `steam-gfx-path`, `steam-profiles-wait` are run
  automatically before Steam starts.

## Documentation

- [Manual](manual/README.md) ([日本語](manual/ja/README.md))
- [Building from source](manual/building.md)
- [Settings](manual/settings.md)
- [How it works](manual/architecture.md)
- [Status and limitations](manual/status.md)


## Credits and license

Fork of FX Steam Launcher (Apache-2.0, © 2026 FX GAMES FZ LLC). Portions of the guest helpers and Mesa patches
are adapted from the public StonkGuy/steamac, r-fallingstar/steamac-lite and Ralsei-x64/Stella forks; see `NOTICE`,
`LICENSE` and `manual/architecture.md`.
Steam, SteamOS, Steam Deck and Steam Frame are trademarks of Valve Corporation. Not affiliated with or endorsed by Valve.
