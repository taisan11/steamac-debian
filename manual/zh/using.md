# 使用启动器

[English](../using.md) · [Русский](../ru/using.md) · **简体中文** · [日本語](../ja/using.md)

← [手册](README.md)

## FX Steam Launcher.app

`host/launcher/build.sh`（或 `./build.sh host`）构建 `work/out/FX Steam Launcher.app` 和
`work/out/steamac-vm`。应用包包含 `libkrun`、`libvirglrenderer`、`libvulkan_kosmickrisp`、
`libepoxy`、`libwmtr_host` / shader store（在已构建时），另有 `libsteamac_voucher_guard.dylib`、
许可证、图标和编译后的本地化。
客户机组件（`Image`、`debian-rootfs.img`、`gvproxy`）**不打包在内**：应用从本分支的
GitHub Releases 下载它们并以 SHA-256 校验，保存到
`~/Library/Application Support/es.fxgam.steamac/guest-assets`（rootfs 映像仅在创建或重建
磁盘时获取）。

CI 发行版中的应用为 ad-hoc 签名（本地构建时使用钥匙串中找到的单个 Developer ID Application
身份）。它可以移动到 `/Applications`。

启动时，应用会打开一个小窗口并显示 **Start SteamOS**：只有在按下启动后 SteamOS 才会启动。
该窗口还提供 **设置…** 和 **退出 FX Steam Launcher**。启动时若没有磁盘，设置助手会提供
**新建磁盘…** 或 **使用现有磁盘**。
磁盘是稀疏 GPT 映像，包含 p1 `rootfs`（ext4，Debian trixie 最小系统）和 p2 `home`
（ext4，首次启动时扩容）。设置 → 高级显示当前映像，可创建、扩展、缩小或回收空间，并提供
**更新 rootfs…**（从最新发行版 rootfs 重建 p1 并保留 `/home`；虚拟机关闭、映像更新后重新启动）。
删除磁盘映像和应用会移除所有内容；本分支不会修改 Mac 的分区表。

诊断：客户机控制台和启动器日志位于
`~/Library/Logs/es.fxgam.steamac/steamac-vm.log`；SIGUSR1 会转储当前帧。

SteamOS 内的浏览器请求（http/https 链接的 `xdg-open` / `steamac-open-url`）会经 `fx.url`
转发到 Mac，并在其默认浏览器中打开。

## 客户机辅助命令（经 SSH 或客户机控制台）

- `steamac-ge-proton` — 从 GitHub 获取最新的 GE-Proton 发行版并解压到
  `~/.local/share/Steam/compatibilitytools.d`。
- `/usr/lib/steamac/steam-fex-eac status` — 显示 EAC/FEX-EAC 运行时状态；开启**实验性游戏支持**后，
  启动器使用 `/usr/lib/steamac/fex-eac` 中的 `fex-eac/` 脚本准备打过补丁的 FEX 运行时
  （包含客户机构建工具 `clang`、`cmake`、`ninja-build`、`lld`、`git`）。
  启用前请在 Steam 中安装 Proton Experimental 和 Proton EasyAntiCheat Runtime。
- `steam-title-defaults` 打印/处理游戏启动选项（`Dragon's Dogma 2`、`PRAGMATA`、
  `DOOM Eternal`）以及按游戏的 GPU 身份/麦克风辅助设置。

## Steam 客户端

在 设置 → 高级 → Steam 客户端 中选择客户端（下次启动生效），或使用
`--steam-client frame|deck|deckbeta`。启动器在内核命令行传递 `steamac.steam_client=…`；
`/usr/local/bin/steamac-steam` 选择分支（`steamdeck_stable`、`steamdeck_publicbeta`，或带
`-deckard` 的 Frame）并启动 Valve 的 ARM64 Steam 客户端。**Steam Deck 客户端**（`deck`）
是默认值。

- **Steam Deck 客户端**（`deck`）：`steamdeck_stable` 上的公开 ARM64 Deck 客户端。
- **Steam Deck 客户端（测试版）**（`deckbeta`）：`steamdeck_publicbeta`。
- **Steam Frame 客户端**（`frame`）：带 `-deckard -steamos3 -gamepadui` 的 Frame 测试版。

引导程序（`steamac-steam-bootstrap`）首次运行时直接下载所选客户端的清单
（按客户端缓存在 `~/.cache/steamac-client-<client>.zip`）并校验其 SHA-256。之后切换客户端
会在 Steam 内下载另一个客户端（进度显示在启动覆盖层中）。Debian 客户机通过 systemd 用户单元
`steam.service` 启动 Steam（默认位于 `gamescope-session.target` 内；旧版 `sway` 回退通过
`steamac.session=sway` 选择）。`steamac-steam` 在启动 Steam 前运行相同的启动前钩子（`steam-profiles-wait`、
`steam-share-library`、`steam-fex-eac`、`steam-gfx-path`、`steam-shader-defaults`、
`steam-idle-screensaver`、`mac-clock-format`、`steam-title-defaults`）。

## 登录

Frame 客户端的 VR 登录界面无法在 2D 虚拟机中使用。在没有记住的账号时
（`config/loginusers.vdf` 中没有 `AllowAutoLogin "1"`），启动器选择公开的 Deck 客户端
（`steamdeck_stable`）进行屏幕上的二维码/密码登录；使用“记住我”登录后，下次启动会回到所选
客户端。无法访问 `client-update.steamstatic.com` 时，登录模式会回退到所选客户端。

登录期间 `connection_log.txt` 中的 `RecvMsgClientLogOnResponse() : 'Try another CM'` 行是账号
登录前正常的 CM 重连。

## 语言

启动器跟随 macOS 语言（英文、俄文、简体中文；本分支包含日文目录）；日志和 CLI 输出保持
英文。字符串目录位于 `host/launcher/Localizable.xcstrings` 和 `InfoPlist.xcstrings`；
`host/launcher/l10n.py` 同步/检查/编译它们（发行版使用 `check --strict`，译者使用
`export`/`import`）。
