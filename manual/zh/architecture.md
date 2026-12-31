# 工作原理

[English](../architecture.md) · [Русский](../ru/architecture.md) · **简体中文** · [日本語](../ja/architecture.md)

← [手册](README.md)

`steamac-debian` 在 Apple Silicon 上启动一个最小化的 Debian trixie 客户机，并在 `gamescope` DRM 会话下直接启动
Valve 的 ARM64 Steam 客户端（Steam Big Picture）。只有在启动器的启动窗口中按下 **Start SteamOS** 后
SteamOS 才会启动。宿主需要 macOS 27 或更新版本，并使用 KosmicKrisp（Metal 4）作为唯一的宿主 Vulkan 驱动。DXMT 是默认的 Windows 游戏路径。

| 目录 | 内容 |
|---|---|
| `host/kosmickrisp/` | KosmicKrisp（Mesa 26.3.2 @ `959338a` 加补丁），运行时无 LLVM，`-Db_ndebug=true`；仅 macOS 26+ / 27+ |
| `host/libepoxy/` | libepoxy 1.5.10，从固定源码为 macOS 15.0 构建 |
| `host/virglrenderer/` | virglrenderer 带 Venus、blob scanout、共享内存与 KosmicKrisp 集成补丁；运行时打开 Vulkan 驱动（`VKR_VULKAN_DRIVER`） |
| `host/libkrun/` | libkrun v2.0.0 与 rutabaga_gfx，带 SteamAC 补丁（macOS 客户机内存、blob scanout、显示尺寸调整、CoreAudio、暂停/恢复、wmtr） |
| `host/dxmt/`, `wmtr/` | 固定 DXMT + 补丁、静态 LLVM 15、airconv、x86-64 与 ARM64EC 负载；`wmtr` 是 winemetal 远程层（虚拟机进程内的 `libwmtr_host.dylib`，客户机 `winemetal.so` 经 virtio-gpu） |
| `host/shader-store/` | 宿主图形栈使用的着色器磁盘缓存辅助程序 |
| `host/launcher/` | `steamac-vm`（Swift/AppKit）：启动窗口、Metal 窗口、MetalFX 超分辨率、可选帧生成、渲染缩放、DXMT 帧率限制、启动/关机覆盖层、输入/控制器（uinput/HID 直通）、音频、剪贴板、浏览器链接转发、共享文件夹、网络、SSH、挂起、设置 |
| `host/vrhost/` | 仅 `include/vrlink.h`（接口头文件）。VR 宿主实现尚未包含在此分支中。 |
| `guest/kernel/` | Linux 7.2.9，全部内置（`CONFIG_MODULES=n`）、4K 页、用于 FEX 的 Apple TSO、uinput/hidraw/hid-playstation、virtio-snd 修复、自适应空闲轮询；配置在 `config/` 与生成的 `config-steamac` |
| `guest/debian/` | Debian trixie 最小覆盖层：`gamescope` DRM 会话（`gamescope-session`、`gamescope-onready`、`gamescope-cleanup`、光标资源）以及旧版 `sway` + Xwayland 回退、自动登录、`steamac-session`、`steamac-steam`、`steamac-steam-bootstrap`、`steamac-prepare-home`、`steamac-mount-share`、`steamac-swap`、`steamac-open-url`/`xdg-open` 浏览器转发、networkd/SSH/swap/share 单元、PipeWire 麦克风规则、sysctl/THP 调优、`steamac-ge-proton` |
| `guest/layer/` | 烘焙进 Debian rootfs 的客户机辅助脚本与单元：`steam-*` 钩子、`steam-title-defaults`、`steam-fex-eac`、`eac-launch`、`fex-eac/`、`doom-eternal`、`audio-layout`、`mac-clock-format`、`steam.service` / `gamescope-session` 用户单元、progress agent 单元 |
| `guest/mesa/` | 用于 aarch64 与 x86_64/i386 的 Venus/zink Mesa ICD；`patches/` 中的本地 Venus/zink 补丁（0003–0010） |
| `guest/progress-agent/` | Rust `fx-progress-agent`：`fx.progress` 进度/会话协议、剪贴板、手柄 HID、睡眠/唤醒、时钟同步、内存回收 |
| `guest/vr/` | 仅 `include/steamac_vr_guest.h`（接口头文件）；尚未包含 VR 运行时。 |
| `scripts/debian/` | 使用 Docker/Apple `container` 构建 Debian rootfs 与 GPT 磁盘；`config.env` 保存软件包与映像设置 |
| `scripts/test/` | 客户机辅助程序的宿主侧检查（标题默认值、音频布局、DXMT 工具、时钟格式、HID、Remote Play 等） |

## 启动与会话

启动器使用原始 arm64 `Image`（无 initramfs）和一个 GPT 磁盘映像启动 libkrun：

- `p1 rootfs`（ext4，标签 `rootfs`）：Debian trixie 最小系统、客户机辅助层、Mesa Venus/zink、
  DXMT 负载。启动器可以在保留 `p2` 的同时从最新的
  `debian-rootfs.img` 重建 p1。
- `p2 home`（ext4，标签 `home`）：Steam 安装、游戏与用户数据；启动时扩容。

内核命令行包含 `root=PARTLABEL=rootfs rw rootwait`、调优默认值
`virtio_snd.msg_timeout_ms=10000 idle_poll_us=200 audit=0 zswap.enabled=0`，以及
`steamac.*` 设置（`steamac.ssh`、`steamac.steam_client`、`steamac.gfx`、`steamac.gpu_mib`、
`steamac.swap_mib`、`steamac.fex_eac`、`steamac.share`、`steamac.share_library`、`steamac.tz`、
`steamac.clock24`、光标大小）。`/etc/fstab` 以 `x-systemd.growfs` 将 `PARTLABEL=home` 挂载到 `/home`。

`steamac-prepare-home.service` 在首次启动（或启动器创建新的空磁盘时）格式化并填充 home 分区。
`getty@tty1` 自动以 `steam` 登录；shell 运行 `steamac-session`，后者默认启动用户
`gamescope-session.target`（当内核命令行包含 `steamac.session=sway` 时则启动旧版 `sway` 会话）。

在 gamescope 模式下：

- `gamescope-session.service`（`Type=notify`）运行 `/usr/lib/steamos/gamescope-session`：
  `/usr/games/gamescope --backend drm --steam --keep-alive --xwayland-count 2 ... -- /usr/lib/steamos/gamescope-onready`。
  Gamescope 拥有 virtio-gpu KMS 设备；其输出使用连接器的首选模式（启动器窗口/显示尺寸），
  Steam 位于 Xwayland `:0`，游戏位于 `:1`。
- `gamescope-onready` 向 systemd 用户管理器导出 `DISPLAY=:0`、`GAMESCOPE_WAYLAND_DISPLAY=gamescope-0`、
  `ENABLE_GAMESCOPE_WSI=1`、`QT_QPA_PLATFORM=xcb` 和 `XDG_CURRENT_DESKTOP=gamescope`，
  通知就绪，并启动 `steam.service`。
- `steam.service` 运行 `steamac-steam`。它首次运行时引导 Steam（`steamac-steam-bootstrap`），
  运行启动前钩子（`steam-profiles-wait`、`steam-share-library`、`steam-fex-eac`、`steam-gfx-path`、
  `steam-shader-defaults`、`steam-idle-screensaver`、`mac-clock-format`、`steam-title-defaults`），选择客户端分支（`deck`、`deckbeta` 或 `frame`，
  在没有记住账号时回退到 Deck 二维码登录），并以 `-gamepadui`（Frame 另带 `-deckard`）运行 Steam。
- `fx-progress-agent.service` 与 `fx-clipboard-agent.service` 由会话 target 引入，并获得
  `DISPLAY=:0`；剪贴板代理同时处理两个 gamescope Xwayland 服务器。
- `/etc/steamac/gamescope-session.conf` 可以覆盖 `STEAMAC_GAMESCOPE_BACKEND`、
  `STEAMAC_GAMESCOPE_MANGOAPP` 或 `STEAMAC_GAMESCOPE_EXTRA_ARGS`。
- 旧版 `sway` 路径（`steamac.session=sway`）保留旧的 `sway` 配置，并由 sway 的自动启动运行
  `steamac-steam`；它仅作为回滚/调试回退。
- 桌面模式仍然不包含在内（没有 Plasma 或其他嵌套桌面）。

`steamac-swap.service` 在设置中启用时按 `steamac.swap_mib=N` 配置 zram。

客户机中没有浏览器：`/usr/local/bin/xdg-open` 与 `steamac-open-url` 通过 `fx.url` virtio-console
端口将 http/https 链接转发给启动器，由启动器在 Mac 的默认浏览器中打开。
Mac 的时区和 12/24 小时制时钟格式始终通过 `steamac.tz=` 和 `steamac.clock24=` 传递
（除非命令行另行覆盖）。

## 宿主显示与音频路径

- **Scanout**：`Renderer` 使用双缓冲 scanout 纹理，并在后台路径上传/写入，
  而不是在上一命令缓冲区上阻塞主线程。`Presenter` 可以在不透明 DXMT 游戏层覆盖整个
  视图时跳过 scanout 上传/绘制，并在该层隐藏或捕获之前追上（`scanoutCatchUp`）。
  `DisplayBackend.Scanout.readyGeneration` 协调最新的就绪帧。
- **呈现节奏**：客户机刷新率独立于 Mac 显示。启动器让一帧在屏幕上保持与该客户机帧
  对应的完整显示刷新次数（均匀节奏），`FrameCap.swift` 导出
  `steamac_game_present_interval` 用于可选的宿主帧率限制。
  `wmtr_host.m` 在 DXMT 路径上以 `presentDrawable:afterMinimumDuration:` 应用该限制。
- **渲染缩放**：`renderScale`（25–100%）缩放客户机显示器的像素尺寸；scanout 被放大到窗口，
  可选使用 MetalFX 超分辨率。启用帧生成时，在呈现的帧上使用 MetalFX。
- **音频**：virtio-snd → CoreAudio。`audio-layout` 在 WirePlumber 启动前读取 VirtIO 播放/采集映射
  并写入 WirePlumber 规则，包括立体声播放/采集的独立时钟。内核命令行把 virtio-snd 控制超时提高到
  10 秒，使缓慢的麦克风权限/启动不会卡住 PipeWire。按游戏阻止麦克风使用
  `PULSE_PROP_steamac_block_record=1` 与 PipeWire Pulse 的 `block-record-stream` 规则。

## DXMT、Vulkan 与兼容性辅助工具

- **仅 KosmicKrisp**：MoltenVK 与 `--vulkan-driver moltenvk` 已移除。所有 Vulkan 工作都经
  Venus → virglrenderer → KosmicKrisp → Metal。
- **默认 DXMT**：`Allow DXMT` 默认开启。`steam-dxmt-tool` 在已安装的 Proton 之上构建精简的兼容工具
  （ARM64EC 基于 Proton 11 ARM64，x86-64 基于 Proton 10.0）；
  `steam-compat-default` 将 DXMT 游戏分配给匹配的工具。`steam-gfx-path` 恢复旧版替换层中
  的 Proton 文件。D3D12 与原生 Vulkan 仍走 Venus；DXMT 处理 D3D11/D3D10。DXMT 的进程内执行器
  不是虚拟机安全边界。
- **按游戏 GPU 身份**：配置可以设置 `STEAMAC_GPU_VENDOR=amd|nvidia`；
  `steam-title-defaults` 将其映射为 `DXVK_CONFIG`/`DXMT_CONFIG` 的 `dxgi.customVendorId` /
  `customDeviceId` / `customDeviceDesc`。Mesa 补丁
  `0009-venus-per-game-gpu-identity.patch` 让 Venus 物理设备向游戏报告选定的 PCI 身份。
  补丁 `0010-venus-DOOM-Eternal-optional-device-features.patch` 与
  `/usr/lib/steamac/doom-eternal` 处理 DOOM Eternal 的启动器/功能请求。
- **标题默认值**：`steam-title-defaults` 维护内置启动选项条目（龙之信条 2、PRAGMATA、DOOM Eternal）
  与配置提供的环境变量词，保留用户在 Steam 中的修改，并在驱动不再支持所需功能时恢复先前值。
- **EAC / FEX-EAC**：`steam-fex-eac`（在启用实验性支持时也由 `steamac-steam` 运行）、`eac-launch`
  与 `fex-eac/` 脚本准备、构建并安装 StonkGuy/FEX 的 `eac-2611` 到 Steam 的 FEX 兼容工具中；
  `steamac-fex-build.service` 可以作为用户单元运行构建。这是实验性的，依赖 Steam 的 FEX 工具与 EAC Runtime。
- **GE-Proton**：`/usr/local/bin/steamac-ge-proton` 从 GitHub 下载最新的 GE-Proton 发行版到
  `~/.local/share/Steam/compatibilitytools.d`。
- **zram / 调优**：`steamac-swap` 使用内核的 LZ4 后端配置 zram；
  `/etc/sysctl.d/90-steamac-perf.conf` 与 `/etc/tmpfiles.d/99-steamac-perf.conf` 应用虚拟机
  内存/THP 碎片整理调优。

## 有意不包含的内容

Sparkle 自动更新、Sentry 崩溃报告、问题报告、游戏统计、Moonlight 串流、
GPTK/Neptune/D3DMetal、桌面模式/Plasma、A/B SteamOS 槽位与 initramfs，以及 MoltenVK
均不属于本分支。Gamescope 是大屏幕模式的
会话合成器；不包含桌面模式。VR 宿主与客户机运行时也尚未实现（仅存在共享接口头文件）。
