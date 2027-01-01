# Using the launcher

**English** · [日本語](ja/using.md)

← [Manual](README.md)

## FX Steam Launcher.app

`host/launcher/build.sh` (or `./build.sh host`) builds `work/out/FX Steam Launcher.app` and
`work/out/steamac-vm`. The app bundle contains `libkrun`, `libvirglrenderer`, `libvulkan_kosmickrisp`,
`libepoxy`, `libwmtr_host` / shader store (when built), plus `libsteamac_voucher_guard.dylib`,
licenses, icons and compiled localizations.
Guest components (`Image`, `debian-rootfs.img`, `gvproxy`) are **not bundled**: the app downloads them
from the fork's GitHub Releases with SHA-256 verification into
`~/Library/Application Support/es.fxgam.steamac/guest-assets` (the rootfs image is fetched only when
creating or re-imaging a disk).

The app is ad-hoc signed in CI releases (or with the single Developer ID Application identity found in
the keychain when built locally). It can be moved to `/Applications`.

On launch, the app opens a small window with **Start SteamOS**: SteamOS boots only after you press
Start. The window also has **Settings…** and **Quit FX Steam Launcher**. On launch without a disk,
the setup assistant offers **Create New Disk…** or **Use an Existing Disk**.
The disk is a sparse GPT image with p1 `rootfs` (ext4, Debian trixie minimal) and p2 `home` (ext4, grown
on first boot). Settings → Advanced shows the current image, lets you create, grow, shrink or reclaim
space, and has **Update rootfs…** (re-images p1 from the latest release rootfs while preserving `/home`;
if SteamOS is running it shuts down, updates and restarts; if SteamOS has not been started, Settings from
the Start window updates the disk directly and the next **Start SteamOS** boots the new rootfs). Removing
the disk image and the app removes everything; the fork does not modify the Mac's partition table.

Diagnostics: the guest console and launcher log are in
`~/Library/Logs/es.fxgam.steamac/steamac-vm.log`; SIGUSR1 dumps the current frame.

Browser requests inside SteamOS (`xdg-open` / `steamac-open-url` for http/https links) are forwarded
over `fx.url` to the Mac and open in its default browser.

## Guest helper commands (via SSH or the guest console)

- `steamac-ge-proton` — fetch the latest GE-Proton release from GitHub and extract it into
  `~/.local/share/Steam/compatibilitytools.d`.
- `/usr/lib/steamac/steam-fex-eac status` — show the EAC/FEX-EAC runtime state; with **Experimental game support** enabled
  the launcher unpacks and installs the prebuilt patched FEX payload shipped in the rootfs at
  `/usr/lib/steamac/fex-eac/prebuilt.tar.gz`, sets VRChat's launch options to `eac-launch`, and keeps the
  patched FEX installed if Steam updates its FEX tool while running (`steamac-fex-watch.service`).
  Install Proton Experimental and Proton EasyAntiCheat Runtime in Steam before enabling it. On the DXMT path
  VRChat uses the x86-64 DXMT tool (never the ARM64EC tool, whose Wine cannot load EAC's x86-64 module).
- `steam-title-defaults` prints/handles title launch options (`Dragon's Dogma 2`, `PRAGMATA`,
  `DOOM Eternal`) and per-game GPU identity/microphone helpers.

## Steam client

Choose the client in Settings → Advanced → Steam client (applies next start) or with
`--steam-client frame|deck|deckbeta`. The launcher passes `steamac.steam_client=…` on the kernel command line;
`/usr/local/bin/steamac-steam` selects the branch (`steamdeck_stable`, `steamdeck_publicbeta`, or Frame with
`-deckard`) and starts Valve's ARM64 Steam client. **Steam Deck client** (`deck`) is the default.

- **Steam Deck client** (`deck`): public ARM64 Deck client on `steamdeck_stable`.
- **Steam Deck client (beta)** (`deckbeta`): `steamdeck_publicbeta`.
- **Steam Frame client** (`frame`): Frame beta with `-deckard -steamos3 -gamepadui`.

The bootstrap (`steamac-steam-bootstrap`) downloads the manifest for the selected client directly on first run
(cached per client under `~/.cache/steamac-client-<client>.zip`) and verifies its SHA-256. Switching clients
later downloads the other client inside Steam (progress is shown in the boot overlay). The Debian guest runs
Steam from the systemd user unit `steam.service` (inside `gamescope-session.target`). `steamac-steam` runs the same pre-start hooks
(`steam-profiles-wait`, `steam-share-library`, `steam-gfx-path`, `steam-fex-eac`, `steam-shader-defaults`,
`steam-idle-screensaver`, `mac-clock-format`, `steam-title-defaults`) before launching Steam.

## Signing in

The Frame client's VR sign-in screen is not usable in a 2D VM. With no remembered account
(`config/loginusers.vdf` has no `AllowAutoLogin "1"`), the launcher selects the public Deck client
(`steamdeck_stable`) for the on-screen QR/password sign-in; after signing in with “Remember me”, the next
start returns to the selected client. Without access to `client-update.steamstatic.com`, sign-in mode falls
back to the selected client.

`RecvMsgClientLogOnResponse() : 'Try another CM'` lines in `connection_log.txt` during sign-in are normal CM
reconnects before an account is signed in.

## Languages

The launcher follows the macOS language (English or Japanese); logs and CLI output stay in English. String Catalogs are in
`host/launcher/Localizable.xcstrings` and `InfoPlist.xcstrings`; `host/launcher/l10n.py` syncs/checks/compiles
them (`check --strict` for releases, `export`/`import` for translators).
