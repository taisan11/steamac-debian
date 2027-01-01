# Settings

**English** · [日本語](ja/settings.md)

← [Manual](README.md)

**FX Steam Launcher → Settings…** (Cmd+, also works while the guest has keyboard focus). Settings are
saved in the `es.fxgam.steamac` defaults domain. Fields marked “applies now” take effect immediately;
“next start” fields need a VM restart (the Restart bar at the bottom, or **Restart VM** in the menu).
Command-line flags override saved values for one launch.

## General

- Show boot/shutdown overlay; show the “Still working…” card when the guest GPU goes idle; show the
  “Compiling shaders…” card while shaders compile (can be turned off).
- Follow the Mac's keyboard layout: Steam Big Picture and games type with the Mac's active layout
  (including Japanese JIS symbols). Input-source switches apply immediately; the active layout is
  passed at boot as `steamac.xkb=`.
- Open in full screen; when closing the window: **Shut down SteamOS** or **Suspend**.
- The Mac's time zone and 12/24-hour clock format are always passed to the guest (`steamac.tz=`,
  `steamac.clock24=`); `steamac-prepare-home`/`steamac-session` update `/etc/localtime` and `TZ`, and
  `mac-clock-format` updates Steam's 12/24-hour option. User edits inside Steam/SteamOS win.
- Clipboard sharing: plain/HTML text and images, optionally concealed password-manager items.
- Background behaviour: **Mute sound**, **Pause the game** (freezes only the focused game via cgroup v2),
  and **Lower the game's frame rate** for DXMT games while another app is active (Off / 30 / 15 fps;
  hidden/minimized drops to 10 fps). The game keeps running so online sessions stay connected.
- Frame-pacing statistics log (`--perf-stats`).

## Display

- Physical size source (auto / DPI / mm), refresh rate, window size presets, **Guest display follows the
  window size**, **Use the area behind the notch in full screen**.
- **Retina resolution**: guest display gets the screen's pixel density (sharp UI, 4× pixels).
- **Render scale** (next start): 100% / 75% / 50% / 25% guest pixels per window pixel. Below 100% the guest
  renders fewer pixels and the scanout is upscaled (best with MetalFX super resolution on).
- **Metal Performance HUD** (Apple's overlay, Ctrl+Cmd+P).
- **MetalFX super resolution** (off by default): spatial upscale of the guest picture to the window's pixel size.
- **Frame generation** (off by default, macOS 26+ supported GPU): MetalFX inserts one frame between game frames
  on all graphics paths; on 100 Hz+ displays the game is held to half the refresh rate.
- **Game frame rate limit** (DXMT, live): Off / 30 / 60 fps host-side cap via `presentDrawable:afterMinimumDuration:`.
  Fewer frames reduce heat/GPU power; frame generation has its own pacing.

## Controls

- Release the mouse with Ctrl+Option (Ctrl+Cmd+G toggles); in a focused game a click captures the pointer.
- **Cursor size**: Small, Medium, Standard/Default, Large, Extra large; Small is the default. Maps to `steamac.cursor_scale_height`;
  gamescope uses the matching `--cursor-scale-height` / cursor PNG.
- Virtual controller count 0 (Off) to 4 (fx.pad ports, next start); physical controller selection;
  per-controller player badge; A/B and X/Y swap; dead zone; live input test.
- DualSense passthrough as a real HID device (touchpad, motion, lights, rumble) when supported.

## Sound

- Output device (follow macOS default or choose a CoreAudio device), volume/mute, latency preset
  (Low 10 ms / Normal 20 ms / Safe 60 ms).
- VirtIO playback/capture use independent host clocks; `audio-layout` writes the WirePlumber rules for
  the reported channel layout (including stereo playback+capture). The control timeout is raised to
  10 s (`virtio_snd.msg_timeout_ms=10000`) so microphone permission/startup cannot stall PipeWire.

## Games (per-game profiles)

Stored per Steam app id:

- **Graphics**: Default (DXMT) / Vulkan / DXMT.
- **GPU identity**: Automatic / AMD Radeon RX 6800 XT / NVIDIA GeForce RTX 3070. The guest writes
  `STEAMAC_GPU_VENDOR=amd|nvidia`; `steam-title-defaults` converts it to `DXVK_CONFIG`/`DXMT_CONFIG`
  custom vendor/device/description overrides, and the patched Venus driver reports the chosen PCI identity
  to the game.
- **Microphone**: checkbox. Off adds `STEAMAC_DISABLE_MIC=1`; `steam-title-defaults` turns it into
  `PULSE_PROP_steamac_block_record=1`, and the PipeWire rule sets `block-record-stream` for that game only.
  Playback stays enabled.
- **Launch options**: space-separated `NAME=value` words placed before `%command%` (not arbitrary shell).
  Up to 256 characters; names start with `VKD3D_`, `DXVK_`, `PROTON_`, `WINE_`, `MESA_`, `RADV_`, `VK_`,
  `DXMT_`, `MTL_` or `STEAMAC_`; values allow letters, digits and `_.,:;+-`. The last duplicate wins.
  Root/TOML `steam-title-defaults` built-ins still apply when a profile has no `env`; a user edit in Steam
  wins and removal restores the previous launch options.
- Built-in title helpers: Dragon's Dogma 2 and PRAGMATA (feature-gated VKD3D overrides), DOOM Eternal
  (`/usr/lib/steamac/doom-eternal` launcher + optional device features).

Profiles reach the guest over `fx.progress` (`profiles <base64 JSON>`, `profiles-ok … applied|pending`);
the guest persists them in `~/.config/steamac/game-profiles.json` and asks for a Steam restart when needed.

## Shaders

- KosmicKrisp compilation indicator/progress (**Show indicator while shaders compile** off hides
  the “Compiling shaders…” card; the same switch is in General), shader cache size and usage; clear
  one game's or all caches.
- **Compile shaders without stopping the game**: KosmicKrisp asynchronous compilation
  (`MESA_KK_ASYNC_DRAWS=0` when off).

## Advanced

- VM resources: vCPUs, memory (default automatic = half of Mac RAM, 4–16 GiB), GPU budget display,
  **zram swap** (`swapMiB`, default 0 = off; 128 MiB–32768 MiB in 512 MiB steps). Swap uses the LZ4 kernel
  zram backend when enabled.
- SSH (generated per-disk password, port), network, LAN Remote Play, disk image, Create New Disk…,
  Grow Disk…, Shrink Disk…, Reclaim Disk Space…, **Update rootfs…** (downloads the fork's
  `debian-rootfs.img.gz` and re-images p1 while keeping home; restarts a running SteamOS or updates in
  place from the Start window when SteamOS is not running), shared folder/mount point/Steam library.
- Steam client: Deck stable / Deck beta / Frame; see [Using the launcher](using.md#steam-client).
- **Allow DXMT**: host wmtr/DXMT graphics path (on by default); off uses Vulkan/DXVK.
- WMTR executor library; **Experimental game support (EAC / FEX-EAC)** passes `steamac.fex_eac=1` and runs the installed
  `steam-fex-eac` helper to install the prebuilt patched FEX (install Proton Experimental + Proton EasyAntiCheat
  Runtime first).
- VM RAM/GPU: KosmicKrisp advertises the GPU budget as the Venus device-local heap; Steam/Proton VRAM reports
  follow `steamac.gpu_mib=`. Free page reporting returns freed guest pages to macOS; cache reclaim
  drops caches while no game runs and SteamOS is ready (under host memory pressure, after a game quits
  when the Mac is compressed/low on memory or the cache is large, and periodically while idle when
  SteamOS holds >= 1 GiB of page cache) (`--no-free-page-replace`, `--no-memory-reclaim` disable these).

### Helper commands inside the guest

- `steamac-ge-proton` — download the latest GE-Proton release into `~/.local/share/Steam/compatibilitytools.d`.
- `/usr/lib/steamac/steam-fex-eac status` — inspect the EAC/FEX-EAC runtime; `/usr/lib/steamac/steam-fex-eac` installs/restores the prebuilt payload using
  `fex-eac/prebuilt.tar.gz` and `install-fex-tool.sh`.
- `steam-title-defaults`, `steam-compat-default`, `steam-gfx-path`, `steam-idle-screensaver` run automatically
  from `steamac-steam` before each Steam start.
