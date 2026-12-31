<p align="center"><img src="docs/media/icon.png" width="96" height="96" alt=""></p>

<h1 align="center">steamac-debian</h1>

<p align="center">
<a href="https://github.com/fxgl/steamac">steamac</a> 的分支：在 Apple Silicon 上运行轻量虚拟机，
启动最小化的 Debian trixie 客户机，并在 <code>sway</code> 下直接进入 Steam 大屏幕模式。
宿主机 GPU 仅支持 KosmicKrisp (Metal 4)。
</p>

<p align="center">
<a href="manual/zh/README.md">简体中文文档</a> · <a href="manual/README.md">Manual (English)</a> · <a href="manual/ja/README.md">マニュアル (日本語)</a>
</p>

## 与上游的主要区别

- **仅 KosmicKrisp**：移除 MoltenVK；需要 Apple Silicon 与 **macOS 27 或更新版本**。
- **Debian 客户机，仅大屏幕模式**：最小化 Debian trixie，单一 GPT 磁盘（rootfs + home，ext4）。
  不包含桌面模式、Plasma、gamescope、A/B 槽位或 initramfs；由轻量 `sway` 会话启动 Steam 大屏幕。
- **默认启用 DXMT**：Windows 游戏默认通过 DXMT 直接将 D3D11/10 转为 Metal，也可按游戏配置选择 Vulkan 或 GPTK。
  宿主机执行器为 `wmtr`（`libwmtr_host.dylib`）。
- **精简的宿主机与内核**：已移除 Sentry 崩溃报告、游戏统计和 Sparkle 自动更新。客户机内核为最小化的 Linux 7.2.9，
  `CONFIG_MODULES=n`，并移除仅 Frame/SteamOS 使用的驱动与文件系统。
- **显示路径改进**：双缓冲 scanout 与主线程外的上传等待；不透明 DXMT 游戏层覆盖时跳过 scanout 上传；
  MetalFX 超分辨率与 2× 帧生成；渲染缩放（25–100%）；DXMT 帧率上限（前台/后台/隐藏）。
- **兼容性辅助**：按游戏设置 GPU identity（`STEAMAC_GPU_VENDOR=amd|nvidia`）、按游戏禁用麦克风、
  DOOM Eternal 启动包装器、zram 交换空间（默认 0，使用 LZ4）与 sysctl/THP 调优、EAC/FEX-EAC 辅助脚本
  （`steam-fex-eac`、`eac-launch`、`fex-eac/`）以及客户机内 GE-Proton 安装器 `steamac-ge-proton`。
- **客户机组件从 GitHub 下载**：`Image`、`debian-rootfs.img`、`gvproxy` 不打包进应用，而是从本分支的
  GitHub Releases 下载并校验 SHA-256，存放于
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`。

## 系统要求

- Apple Silicon Mac，macOS 27 或更新版本。
- Steam 账号。
- 源码构建需要：Xcode、Homebrew、Rust、Docker 或 Apple `container`。

## 文档

- [简体中文手册](manual/zh/README.md)
- [Manual (English)](manual/README.md) · [マニュアル (日本語)](manual/ja/README.md)
- [从源码构建](manual/zh/building.md) · [设置](manual/zh/settings.md) · [状态](manual/zh/status.md)

## 许可与致谢

FX Steam Launcher 的分支（Apache-2.0，© 2026 FX GAMES FZ LLC）。部分客户机辅助脚本和 Mesa 补丁参考并改编自
公开的 StonkGuy/steamac、r-fallingstar/steamac-lite 与 Ralsei-x64/Stella 分支；详见 `NOTICE`。
Steam、SteamOS、Steam Deck 与 Steam Frame 是 Valve Corporation 的商标，本项目与 Valve 无关。
