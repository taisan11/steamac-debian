<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
A fork of <a href="https://github.com/fxgl/steamac">steamac</a>: a lightweight VM on Apple Silicon for
Valve's ARM64 Steam client, running Steam Big Picture.<br>
Planned guest: Debian minimal (no desktop environment, single rootfs). GPU: KosmicKrisp (Metal 4) only.
</p>

<p align="center">
<a href="manual/README.md">Manual</a>
</p>

## What is different from upstream

- **KosmicKrisp only**: MoltenVK is removed. Requires **macOS 27 or newer**.
- **DXMT on by default**: Windows games use DXMT (D3D11/10 straight to Metal) unless a per-game profile
  selects Vulkan or GPTK. Expandable via `host/dxmt` patches and `wmtr`.
- **Big Picture only**: Desktop Mode is removed. One fullscreen Steam session.
- **No crash reports, no game statistics**: nothing is uploaded by the app. **Help → Report a Problem…**
  saves a report folder on your Mac for you to attach to a GitHub issue.
- **Guest OS (in progress)**: Debian trixie minimal instead of SteamOS, single rootfs + home partition,
  no A/B slots, no initramfs. Steam Big Picture starts under a lightweight Wayland compositor (`sway`).
- **Guest components from GitHub**: `Image`, `debian-rootfs.img` and `gvproxy` are not bundled in the
  app/DMG. The app downloads them from the fork's GitHub Releases (with SHA-256 verification) into
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`. `debian-rootfs.img` is fetched only
  for OS installation/re-image and discarded once the disk has been created/updated.

See `PLAN.md` in the workspace for the full phase plan.

## Requirements

- A Mac with Apple silicon and macOS 27 or later.
- A Steam account.

## Building from source

See [Building from source](manual/building.md). Build steps and guest changes are tracked in `PLAN.md`.

## Credits and license

Fork of FX Steam Launcher (Apache-2.0, © 2026 FX GAMES FZ LLC). See `LICENSE` and `NOTICE`.
Steam, SteamOS and Steam Deck are trademarks of Valve Corporation. Not affiliated with or endorsed by Valve.
