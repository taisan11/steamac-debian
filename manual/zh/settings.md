# 设置

[English](../settings.md) · [Русский](../ru/settings.md) · **简体中文** · [日本語](../ja/settings.md)

← [手册](README.md)

**FX Steam Launcher → 设置…**（Cmd+,，客户机持有键盘焦点时也可用）。设置保存在
`es.fxgam.steamac` 默认值域中。标为“立即生效”的字段立即生效；“下次启动”字段需要重启虚拟机
（底部的重启栏，或菜单中的 **重启虚拟机**）。命令行标志在单次启动中覆盖已保存的值。

## 通用

- 显示启动/关机覆盖层；当客户机 GPU 空闲时显示“仍在工作…”卡片。
- 全屏打开；关闭窗口时：**关闭 SteamOS** 或 **挂起**。
- **使用 Mac 的时区和时钟格式**（默认开）：向 Debian 客户机传递 `steamac.tz=` 和
  `steamac.clock24=`；`steamac-prepare-home`/`steamac-session` 更新 `/etc/localtime` 与 `TZ`，
  `mac-clock-format` 更新 Steam 的 12/24 小时选项。用户在 Steam/SteamOS 内的修改优先。
- 剪贴板共享：纯文本/HTML 文本和图像，可选包含密码管理器的隐藏项。
- 后台行为：**静音**、**暂停游戏**（仅通过 cgroup v2 冻结当前获得焦点的游戏），
  以及当另一个应用活跃时对 DXMT 游戏 **降低游戏帧率**（关闭 / 30 / 15 fps；
  隐藏/最小化时降到 10 fps）。游戏继续运行，因此在线会话保持连接。
- 帧节奏统计日志（`--perf-stats`）；报告问题。

## 显示

- 物理尺寸来源（自动 / DPI / mm）、刷新率、窗口大小预设、**客户机显示跟随窗口大小**、
  **全屏时使用刘海后方的区域**。
- **Retina 分辨率**：客户机获得屏幕的像素密度（界面清晰，4× 像素）。
- **渲染缩放**（下次启动）：每个窗口像素对应 100% / 75% / 50% / 25% 客户机像素。低于 100% 时
  客户机渲染更少像素，scanout 被放大（配合开启 MetalFX 超分辨率效果最佳）。
- **Metal 性能 HUD**（Apple 的叠加层，Ctrl+Cmd+P）。
- **MetalFX 超分辨率**（默认关）：将客户机画面空间放大到窗口的像素尺寸。
- **帧生成**（默认关，支持 macOS 26+ 的 GPU）：MetalFX 在所有图形路径的游戏帧之间插入一帧；
  在 100 Hz 及以上的显示器上，游戏被限制到刷新率的一半。
- **游戏帧率限制**（DXMT，实时）：通过 `presentDrawable:afterMinimumDuration:` 在宿主侧限制为
  关闭 / 30 / 60 fps。更少的帧可减少发热/GPU 功耗；帧生成有自己的节奏。

## 鼠标

- 在游戏中捕获鼠标；按游戏覆盖自动捕获设置及游戏列表（重命名/移除）。
- **光标大小**：小、中、标准/默认、大、超大，默认为小。映射到 `steamac.cursor_scale_height`，
  gamescope 使用对应的 `--cursor-scale-height` / 光标 PNG；旧版 sway 回退将其映射为
  `XCURSOR_SIZE`（`WLR_NO_HARDWARE_CURSORS=1`）。

## 控制器

- 虚拟控制器开关；物理控制器选择；每个控制器的玩家徽标；更多控制器作为玩家 2–4；
  A/B 与 X/Y 互换；死区；实时输入测试。
- 在支持时直通 DualSense 作为真实 HID 设备（触摸板、运动传感器、灯光、振动）。

## 声音

- 输出设备（跟随 macOS 默认或选择 CoreAudio 设备）、音量/静音、延迟预设
  （低 10 ms / 普通 20 ms / 稳定 60 ms）。
- VirtIO 播放/采集使用独立的宿主机时钟；`audio-layout` 为报告的声道布局写入 WirePlumber 规则
  （包括立体声播放+采集）。控制超时提高到 10 s（`virtio_snd.msg_timeout_ms=10000`），
  因此麦克风权限/启动不会卡住 PipeWire。

## 串流

- 选择加入的 Moonlight 宿主（默认关），用于从另一台设备游玩正在运行的虚拟机会话；
  局域网 Remote Play 同样为选择加入。

## 游戏（按游戏配置）

按 Steam 应用 ID 存储，独立于鼠标自动捕获：

- **图形**：默认（DXMT）/ Vulkan / DXMT / GPTK。
- **GPU 身份**：自动 / AMD Radeon RX 6800 XT / NVIDIA GeForce RTX 3070。客户机写入
  `STEAMAC_GPU_VENDOR=amd|nvidia`；`steam-title-defaults` 将其转换为 `DXVK_CONFIG`/`DXMT_CONFIG`
  自定义厂商/设备/描述覆盖，打过补丁的 Venus 驱动向游戏报告选定的 PCI 身份。
- **麦克风**：复选框。关闭会添加 `STEAMAC_DISABLE_MIC=1`；`steam-title-defaults` 将其转为
  `PULSE_PROP_steamac_block_record=1`，PipeWire 规则仅为该游戏设置 `block-record-stream`。
  播放保持启用。
- **启动选项**：空格分隔的 `NAME=value` 词，放在 `%command%` 之前（不是任意 shell）。
  最多 256 个字符；名称以 `VKD3D_`、`DXVK_`、`PROTON_`、`WINE_`、`MESA_`、`RADV_`、`VK_`、
  `DXMT_`、`MTL_` 或 `STEAMAC_` 开头；值允许字母、数字和 `_.,:;+-`。最后一个重复项生效。
  当配置没有 `env` 时，root/TOML 中的 `steam-title-defaults` 内置条目仍然适用；
  用户在 Steam 中的修改优先，移除修改会恢复先前的启动选项。
- 内置标题辅助工具：龙之信条 2 与 PRAGMATA（按功能启用的 VKD3D 覆盖）、DOOM Eternal
  （`/usr/lib/steamac/doom-eternal` 启动器 + 可选设备功能）。

配置通过 `fx.progress` 到达客户机（`profiles <base64 JSON>`，`profiles-ok … applied|pending`）；
客户机将它们保存在 `~/.config/steamac/game-profiles.json`，并在需要时请求重启 Steam。

## 着色器

- KosmicKrisp 编译指示/进度、着色器缓存大小与用量；清除单个游戏或全部缓存。
- **编译着色器时不暂停游戏**：KosmicKrisp 异步编译
  （关闭时 `MESA_KK_ASYNC_DRAWS=0`）。

## 高级

- 虚拟机资源：vCPU、内存（默认自动 = Mac 内存的一半，4–16 GiB）、GPU 预算显示、
  **zram swap**（`swapMiB`，默认 0 = 关闭；128 MiB–32768 MiB，步长 512 MiB）。启用时
  swap 使用内核 LZ4 zram 后端。
- SSH（每磁盘生成的密码、端口）、网络、局域网 Remote Play、磁盘映像、新建磁盘…、
  扩展磁盘…、缩小磁盘…、回收磁盘空间…、**更新 rootfs…**（下载本分支的
  `debian-rootfs.img.gz` 并重建 p1，同时保留 home）、共享文件夹/挂载点/Steam 库。
- Steam 客户端：Deck 稳定版 / Deck 测试版 / Frame；见[使用启动器](using.md#steam-客户端)。
- **允许 DXMT**：宿主 wmtr/DXMT 图形路径（默认开）；关闭则使用 Vulkan/DXVK。
- **允许 GPTK**：实验性的外部 Apple `D3DMetal.framework` 路径（需要 Rosetta 和 Proton 11 ARM64）。
- WMTR 执行器库；**实验性游戏支持（EAC / FEX-EAC）** 传递 `steamac.fex_eac=1` 并运行内置的
  `steam-fex-eac` 辅助工具（包含客户机构建工具；请先安装 Proton Experimental + Proton EasyAntiCheat
  Runtime）。
- 虚拟机 RAM/GPU：KosmicKrisp 将 GPU 预算通告为 Venus 的 device-local 堆；Steam/Proton 的显存
  报告跟随 `steamac.gpu_mib=`。Free page reporting 将空闲的客户机页面归还给 macOS；内存压力回收
  在没有游戏运行时丢弃缓存（`--no-free-page-replace`、`--no-memory-reclaim` 可禁用这些功能）。

### 客户机内的辅助命令

- `steamac-ge-proton` — 将最新的 GE-Proton 发行版下载到 `~/.local/share/Steam/compatibilitytools.d`。
- `/usr/lib/steamac/steam-fex-eac status` — 检查 EAC/FEX-EAC 运行时；`/usr/lib/steamac/steam-fex-eac` 使用
  `fex-eac/build-fex.sh` 和 `install-fex-tool.sh` 准备/恢复它。
- `steam-title-defaults`、`steam-compat-default`、`steam-gfx-path`、`steam-idle-screensaver`
  在每次启动 Steam 前由 `steamac-steam` 自动运行。
