# Vulkan drivers, DXMT and compatibility

**English** · [Русский](ru/vulkan-drivers.md) · [简体中文](zh/vulkan-drivers.md) · [日本語](ja/vulkan-drivers.md)

← [Manual](README.md)

## Graphics paths

| Path | When | How it works |
|---|---|---|
| **DXMT** (default for Windows D3D11/10) | `Allow DXMT` is on by default; per-game profile can select DXMT | DXMT's `d3d11`/`dxgi`/`d3d10core` + `winemetal` talk over virtio-gpu (wmtr) to `libwmtr_host.dylib` inside the VM process on the Mac, which presents a `CAMetalLayer` directly on Metal |
| **Vulkan → Venus → KosmicKrisp** | `Allow DXMT` off, or per-game profile selects Vulkan | Guest Vulkan/DXVK/vkd3d-proton → Venus ICD → virglrenderer → KosmicKrisp (Mesa on Metal 4) |
| **GPTK / Neptune** (optional, experimental) | Per-game profile selects GPTK (or `--gptk PATH`); requires Rosetta and Proton 11 ARM64 | Apple's `D3DMetal.framework` (supplied by the user) through the Neptune/D3DMetal adapter |

**KosmicKrisp is the only host Vulkan driver.** MoltenVK is removed from this fork;
`--vulkan-driver moltenvk` and the old driver picker are not supported. The host must run macOS 27
or newer. KosmicKrisp lives in `host/kosmickrisp/` (Mesa 26.3.2 @ `959338a` plus local patches) and
is loaded at runtime by virglrenderer via `VKR_VULKAN_DRIVER=@rpath/libvulkan_kosmickrisp.dylib`.
The boot overlay logs the path as `Venus → KosmicKrisp`.

The host checks that Metal's module cache is writable before initialising Metal; if not, it
redirects Metal to `~/Library/Caches/es.fxgam.steamac/metal-compiler` and logs the decision. A
failed host pipeline becomes a placeholder in virglrenderer (draws/dispatches dropped) instead
of passing `VK_NULL_HANDLE` to the guest.

Switching Mesa/KosmicKrisp versions changes the Venus pipeline cache UUID, so shader caches are
rebuilt on the first start after an update.

## DXMT details

- DXMT is built from pinned sources in `host/dxmt/` with patches, static LLVM 15, airconv and
  both x86-64 and ARM64EC payloads (`guest/layer` installs them under `/usr/lib/steamac/dxmt/`).
- Before Steam starts, `steam-dxmt-tool` creates thin compatibility tools over installed Protons:
  **SteamMac DXMT (ARM64EC)** from **Proton 11.0 (ARM64)** with the ARM64EC payload, and
  **SteamMac DXMT (x86-64)** from **Proton 10.0** with the x86-64 payload. Tools use symlinks into
  the installed Proton, so Proton updates apply automatically.
- `steam-compat-default` maps eligible Windows games to the matching DXMT tool (ARM64EC when
  available, else x86-64) when DXMT is allowed. Eligible titles are installed Windows games
  (`libraryfolders.vdf`/`appcache`), excluding titles with a user-chosen Steam compatibility tool.
  The `0` wildcard is never used. Turning DXMT off removes these mappings on the next Steam start.
- `steam-gfx-path` puts back Proton files that older layers swapped in place.
- Native Vulkan and D3D12 (vkd3d-proton) stay on Venus. DXMT is for D3D11/D3D10 (not D3D9).
  DXMT has no stream output and other compatibility gaps; expect first-use Metal shader
  compilation.
- **Security:** with DXMT enabled, guest programs can run code in the VM process on the Mac with
  your user's rights. The executor and DXMT's raw-host-address protocol are not a VM security
  boundary. Enable only for trusted guest software.

`wmtr_host.m` also implements the host DXMT frame cap: when Settings → Display → **Game frame rate
limit** is set (or the background frame limit applies), `steamac_game_present_interval` is passed
to `presentDrawable:afterMinimumDuration:` for DXMT presents.

## Per-game GPU identity

Settings → Games (per-game profile) → **GPU identity** writes `STEAMAC_GPU_VENDOR=amd|nvidia` into
the profile's launch environment. Before Steam starts, `steam-title-defaults` converts it into
`DXVK_CONFIG` and `DXMT_CONFIG` entries:

- `amd`: `dxgi.customVendorId=1002;dxgi.customDeviceId=73bf;dxgi.customDeviceDesc="AMD Radeon RX 6800 XT"`
- `nvidia`: `dxgi.customVendorId=10de;dxgi.customDeviceId=2484;dxgi.customDeviceDesc="NVIDIA GeForce RTX 3070"`

The Venus guest driver patch `guest/mesa/patches/0009-venus-per-game-gpu-identity.patch` also makes
the Vulkan physical device report that PCI vendor/device/name when the process has
`STEAMAC_GPU_VENDOR` set (the underlying device UUID is preserved for adapter matching). Rebuild
the Debian Mesa (`scripts/debian/build-mesa.sh`) after changing Mesa patches.

## DOOM Eternal and title defaults

- Patch `guest/mesa/patches/0010-venus-DOOM-Eternal-optional-device-features.patch` normalizes
  DOOM Eternal's optional device feature requests on Venus.
- `/usr/lib/steamac/doom-eternal` launches `DOOMEternalx64vk.exe` directly instead of the optional
  idTech launcher, defaults `STEAMAC_GPU_VENDOR=amd`, and sets `VN_PERF=no_async_set_alloc` so the
  host handles the frame pool's sampler allocation. `steam-title-defaults` installs the wrapper
  as DOOM Eternal's (782330) launch option, preserving user edits.
- `steam-title-defaults` also holds built-in VKD3D launch-option defaults for Dragon's Dogma 2
  and PRAGMATA, feature-gated by what the Venus device advertises.

## Optional GPTK (D3DMetal)

`host/virglrenderer` includes the Neptune/D3DMetal adapter (built with
`./build.sh d3dmetal`; requires `D3DMetal.framework` from the user's own installation, not
redistributed). Enable it per game via the GPTK profile or `--gptk PATH`; it needs Rosetta and
Proton 11 ARM64. See [Settings](settings.md) for the toggle.

## Known graphics limitations

- D3D12 feature level is generally 12_0 on KosmicKrisp (vkd3d-proton); SM 6.0 normally, with
  explicit overrides such as `VKD3D_SHADER_MODEL=6_6` for titles that check it. Denormals are not
  preserved on Apple GPUs, so SM 6.2+ cannot be offered natively.
- Sparse 3D textures are unavailable on Metal; some tiled-resource behaviors differ.
- `logicOp` is unavailable; zink emits a warning.
- VR is unsupported in this fork (no VR host/runtime/Proton `vrclient` integration yet).
