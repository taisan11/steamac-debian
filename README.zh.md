<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
<a href="https://github.com/fxgl/steamac">steamac</a> 的分支：在 Apple Silicon 上运行轻量虚拟机，
启动最小化的 Debian trixie 客户机，并在 <code>gamescope</code> DRM 会话下直接启动 Valve 的 ARM64 Steam 客户端（Steam 大屏幕模式）。
宿主机 GPU 仅支持 KosmicKrisp (Metal 4)。
</p>

<p align="center">
<a href="manual/zh/README.md">简体中文文档</a> · <a href="manual/README.md">Manual (English)</a> · <a href="manual/ja/README.md">マニュアル (日本語)</a>
</p>

## 与上游的主要区别

- **仅 KosmicKrisp**：移除 MoltenVK；需要 Apple Silicon 与 **macOS 27 或更新版本**。
- **Debian 客户机，仅大屏幕模式**：最小化 Debian trixie，单一 rootfs + home GPT 磁盘（ext4）。
  不包含桌面模式、Plasma、A/B 槽位或 initramfs。`gamescope` DRM 会话（来自 trixie-backports contrib 的 3.16.22）
  以 `--steam` 集成运行 Steam 大屏幕模式；只有在启动器的启动窗口中按下 **Start SteamOS** 后才会启动 SteamOS。
  通过 `steamac.session=sway` 仍可使用旧版 `sway` 会话。
- **默认启用 DXMT**：Windows 游戏默认使用 DXMT（D3D11/10 直接转为 Metal），除非按游戏配置选择 Vulkan。
  宿主机执行器为 `wmtr`（`libwmtr_host.dylib`）；DXMT 作为客户机负载包含在内。
- **精简的宿主机与内核**：已移除 Sentry 崩溃报告、问题报告、Moonlight 串流、GPTK、游戏统计和 Sparkle 自动更新。
  客户机内核为最小化的 7.2.9 构建，`CONFIG_MODULES=n`，并移除仅 Frame/SteamOS 使用的驱动与文件系统。
- **显示路径改进**：双缓冲 scanout 与主线程外的上传等待；不透明 DXMT 游戏层覆盖时跳过 scanout 上传；
  MetalFX 超分辨率与 2× 帧生成；渲染缩放（25–100%）；宿主侧 DXMT 帧率上限（前台/后台/隐藏），
  以及更高的刷新率/运行时设置。
- **客户机集成**：Mac 的时区和 12/24 小时制时钟格式始终传递给客户机；在 SteamOS 中打开的 http(s) 链接
  会转发到 Mac 的默认浏览器。
- **兼容性辅助**：
  - 按游戏设置 GPU 身份（`STEAMAC_GPU_VENDOR=amd|nvidia`，Mesa Venus 补丁）以及按游戏禁用麦克风；
  - DOOM Eternal 启动包装器与 `steam-title-defaults` 钩子；
  - zram 交换空间设置（默认 0），在内核中使用 LZ4，以及 sysctl/THP 调优；
  - EAC/FEX-EAC 辅助（`steam-fex-eac`、`eac-launch`、`fex-eac/` 构建脚本）与实验性游戏支持；
  - 客户机内的 GE-Proton 安装器 `steamac-ge-proton`。
- **客户机组件从 GitHub 下载**：`Image`、`debian-rootfs.img` 和 `gvproxy` 不打包进应用/DMG。
  应用从本分支的 GitHub Releases 下载并校验 SHA-256，存放于
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`。`debian-rootfs.img` 仅在安装/重建映像时获取，
  并在磁盘创建/更新后丢弃。

## 系统要求

- Apple Silicon Mac，macOS 27 或更新版本。
- Steam 账号。
- 源码构建需要：Xcode、Homebrew、Rust、Docker 或 Apple `container`。

## 辅助命令（Debian 客户机内）

- `steamac-ge-proton` — 下载最新 GE-Proton 并安装到 Steam 的 `compatibilitytools.d`。
- `/usr/lib/steamac/steam-fex-eac status` / `/usr/lib/steamac/steam-fex-eac` — 在启用 **设置 → 高级
  → 实验性游戏支持** 时准备或检查 EAC/FEX-EAC 运行时。构建 FEX 需要客户机中的 `clang`、`cmake`、`ninja-build`、
  `lld` 和 `git`（已包含在 rootfs 中）。
- `steam-title-defaults`、`steam-dxmt-tool`、`steam-compat-default`、`steam-gfx-path`、`steam-profiles-wait`
  会在 Steam 启动前自动运行。

## 文档

- [简体中文手册](manual/zh/README.md)
- [Manual (English)](manual/README.md) · [マニュアル (日本語)](manual/ja/README.md)
- [从源码构建](manual/zh/building.md)
- [设置](manual/zh/settings.md)
- [工作原理](manual/zh/architecture.md)
- [状态与限制](manual/zh/status.md)

## 许可与致谢

FX Steam Launcher 的分支（Apache-2.0，© 2026 FX GAMES FZ LLC）。部分客户机辅助脚本和 Mesa 补丁参考并改编自
公开的 StonkGuy/steamac、r-fallingstar/steamac-lite 与 Ralsei-x64/Stella 分支；详见 `NOTICE`、`LICENSE` 与
`manual/architecture.md`。
Steam、SteamOS、Steam Deck 与 Steam Frame 是 Valve Corporation 的商标，本项目与 Valve 无关。
