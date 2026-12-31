# 更新与隐私

[English](../privacy-and-updates.md) · [Русский](../ru/privacy-and-updates.md) · **简体中文** · [日本語](../ja/privacy-and-updates.md)

← [手册](README.md)

## 发送什么

- **启动器不会自动上传任何内容。** 本分支已移除崩溃报告（Sentry）、游戏统计
  和 Sparkle 自动更新器。
- **客户机组件**（`Image`、`debian-rootfs.img`、`gvproxy`）按需从 GitHub 下载：
  `Image.gz` 与 `debian-rootfs.img.gz` 来自 `taisan11/steamac-debian` 最新发布的发行版，
  并使用该发行版的 `SHA256SUMS` 校验；`gvproxy` 来自其固定的上游 GitHub 发行版，
  并使用内置的 SHA-256 校验。文件缓存在
  `~/Library/Application Support/es.fxgam.steamac/guest-assets`。
- **root 文件系统更新是手动的**：设置 → 高级 → 磁盘映像 → **更新 rootfs…**
  下载发行版的 `debian-rootfs.img.gz`，校验后仅重建分区 1（`rootfs`），保留 `home`。
  缓存的 rootfs 映像在创建或重建磁盘后被丢弃。
- **报告问题** 只把报告文件夹保存在**本机**；不会上传任何内容。如需分享，请自行将其附加到
  GitHub issue（见[报告问题](report-a-problem.md)）。
- 客户机中的 Steam 客户端和游戏与任何 Steam 安装一样，会与 Valve 的服务和游戏发行商通信。
  在客户机内运行 `steamac-ge-proton` 时会联系 GitHub。

## 更新

- 本分支的启动器本身没有自动更新检查或 appcast。请从本分支的 GitHub Releases 手动下载
  较新的 DMG。
- 客户机内核/rootfs 更新通过 GitHub Releases 分发，并使用 **更新 rootfs…** 应用
  （或创建新磁盘）。Debian 客户机为单槽位；没有 A/B OTA 回滚，但保留先前的 rootfs 映像
  可以手动回滚。
- Steam 客户端更新、Proton 下载和游戏更新照常在 Steam 内进行。
