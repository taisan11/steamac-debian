# 剪贴板与共享文件夹

[English](../clipboard-and-shared-folder.md) · [Русский](../ru/clipboard-and-shared-folder.md) · **简体中文** · [日本語](../ja/clipboard-and-shared-folder.md)

← [手册](README.md)

## 剪贴板

设置 → 通用 → **与 SteamOS 共享剪贴板**（默认开，立即生效）：Mac 上复制的文本（UTF-8）
与 PNG 图片可粘贴到 Debian 客户机中（Steam 文本框与游戏里的 Ctrl+V），反向亦可；
上限为 1 MiB 文本和每张图片 16 MiB（超出项会被跳过并记录一行日志）。密码管理器标记为隐藏或临时
（`org.nspasteboard.ConcealedType` / `TransientType`）的内容会留在 Mac 上，除非开启**包含隐藏
（密码管理器）内容**。启动器只在应用活跃且虚拟机运行时按 0.5 秒定时器检查粘贴板的 `changeCount`，
并在每次激活时检查一次——绝不在后台、挂起或睡眠时检查；客户机发来的图片在 Mac 上以 PNG + TIFF 形式落地。

传输：virtio-console 端口 `fx.clipboard`，分帧的二进制消息（`HELLO` / `STATE` /
带序列号的 `SET` / `ACK`；`host/launcher/Sources/steamac-vm/Clipboard.swift`、
`guest/progress-agent/src/clipboard.rs`）。客户机中，用户服务
`fx-clipboard-agent.service`（`fx-progress-agent clipboard`，由 `steamac-session` 启动）持有并
监视客户机 Xwayland 显示器（gamescope `:0` 上的 Steam / `:1` 上的游戏，或旧版 sway 的 Xwayland）
上的 `CLIPBOARD`（XFixes；TARGETS、UTF8_STRING、
text/plain;charset=utf-8、TEXT、STRING、image/png，超过 256 KiB 时使用 INCR）。回声抑制按
内容进行，因此一次复制就是一次传输。显示器出现时已有的选择不会发送到 Mac；改为在那里提供
共享内容。`--control-fifo` 支持 `chord KEYCODE ctrl`（例如 `chord 9 ctrl` = 客户机中的
Ctrl+V）与 `set shareClipboard on|off`。

## 共享文件夹

**设置 → 高级 → 共享文件夹**（下次启动生效）将一个 Mac 文件夹以标签为 `macshare` 的
virtio-fs 设备暴露给 Debian 客户机，每次启动时挂载到 **SteamOS 中的挂载点**（默认
`/home/steam/MacShare`）。文件原地读写，不进行复制：存放在 Mac 上的游戏以 Mac 磁盘的速度加载，
客户机写入的内容立即出现在 Mac 上。默认关闭（未选择文件夹）。命令行：`--share DIR`、
`--share-mount PATH`、单次启动用 `--no-share`。

共享文件夹时，**用作 Steam 库** 默认开启（下次启动生效）。客户机在 Steam 启动前创建
**`<mount>/SteamLibrary/steamapps`** 并注册 `<mount>/SteamLibrary`；无需“添加驱动器”对话框。
在 Steam 的存储设置和安装位置选择器中，它显示为名为 **Mac Share** 的第二个库。
`--share-library` / `--no-share-library` 可为单次启动覆盖此设置；关闭它不会删除文件，也不会移除
已注册的库。

注册是**每个客户机库路径一次**。之后在 Steam 中移除会得到尊重，即使切换到另一个共享文件夹再切回
也一样。标记文件为 `~/.local/share/Steam/config/steamac-share-library.json`（与 `config.vdf`
同目录）；若要在 Steam 停止时自动重新注册被移除的路径，请从标记中移除该路径。仅更换 Mac 文件夹
而保持相同的客户机挂载路径不会重新注册。

**文件系统：推荐 APFS。** Proton 将 Windows 前缀存放在每个库的 `steamapps/compatdata` 中；
这些需要符号链接，而不仅仅是可写的游戏文件。钩子以 `steam` 身份在挂载的共享文件夹上探测创建并
跟随符号链接，若失败则跳过注册（包括没有符号链接的 exFAT）。普通的不区分大小写 APFS 共享在
Linux 中仍不区分大小写：需要仅大小写不同文件名的游戏仍需区分大小写的宗卷或虚拟机的内部库。
此功能不会把 Mac/Windows 的 Steam 库转换为 Linux 库；请为客户机使用单独的文件夹。

实现：`steamac-share.service` 运行 `/usr/local/bin/steamac-mount-share`（读取
`steamac.share=PATH`，校验其位于 `/home/steam/` 下，拒绝符号链接，挂载 `virtiofs macshare`）。
Steam 启动前，`steam-share-library` 先用 `findmnt -t virtiofs` 检查确切的挂载点，再操作任何文件；
它以原子方式编辑 `steamapps/libraryfolders.vdf` 与 `config/libraryfolders.vdf`，保留现有条目；
Steam 自行分配 ID 和大小。如果之前注册的共享文件夹不存在，Steam 会保留该条目但记录
“Install folder … not mounted”；共享文件夹恢复前无法使用。此时钩子不修改列表和标记。
请在启动虚拟机前保持外接宗卷已连接；若缺失请重新连接并重启。

启动器用 `krun_fs_device_new` 添加设备，并在内核命令行传递 `steamac.share=PATH`；启动时缺失的
文件夹会被记录并跳过（只有显式 `--share` 会拒绝启动）。设置行会以红色显示未找到。

**安全。** 按 libkrun 的安全模型，virtio-fs 不会把客户机限制在共享目录内：在 macOS 上查找不会
过滤 `..`，且启动器没有沙盒。设置共享后，客户机中的 root 可能读取你的 Mac 用户能读取的任何内容，
并在该用户可写的位置写入。仅与你信任的客户机共享，不需要时请关闭共享。
