# 状态与限制

[English](../status.md) · [Русский](../ru/status.md) · **简体中文** · [日本語](../ja/status.md)

← [手册](README.md)

## 状态

**可工作 / 已由本分支的构建与测试验证**

- 本分支构建并发布 Debian trixie 最小客户机：最小化的 Linux 7.2.9 `Image`
  （`CONFIG_MODULES=n`）、`debian-rootfs.img`（含 Mesa Venus/zink、DXMT 负载、
  客户机辅助工具与构建工具的 ext4 rootfs）以及稀疏 GPT 磁盘（`p1 rootfs` + `p2 home`）。
- 客户机内核配置检查通过（234 项检查）；内核现在包含 zram LZ4
  后端及默认压缩、LRU generation 以及先前的 virtio/Tso/ALSA/VRR/空闲轮询补丁。
- macOS 宿主应用使用 KosmicKrisp（已移除 MoltenVK）、libkrun、virglrenderer、
  DXMT/wmtr 和 Swift 启动器构建；ad-hoc DMG 由宿主工作流构建并附加到
  GitHub Release。
- 客户机辅助测试套件在本地通过：`audio-layout`、`steam-title-defaults`（17 项测试）、
  `steam-compat-default`（19 项测试）、`mac-clock-format`（6 项测试），以及 shell/Python 语法
  检查和 `guest/progress-agent` 的 `cargo check`。
- 启动器的 Swift 构建与 `--selftest-settings` 类自检包含新的帧率限制
  自检；Python 辅助脚本和发布资源在 CI 期间验证。

**实验性 / 需要运行时验证**

- **新的显示路径改动**：双缓冲异步 scanout 上传、在不透明 DXMT 层下跳过 scanout
  并追赶，以及 `DisplayBackend.readyGeneration`。
- **DXMT 宿主帧率限制 / 后台帧率限制**（`FrameCap.swift`、
  `wmtr_host.m` 中的 `presentDrawable:afterMinimumDuration:`）与 **渲染缩放**（25–100%）。
- **立体声独立时钟的音频布局** 以及通过 PipeWire `block-record-stream` 的按游戏禁用麦克风
  （脚本测试通过；端到端客户机音频需要运行虚拟机）。
- **按游戏 GPU 身份** 与 DOOM Eternal 辅助工具：已包含 Mesa 补丁 0009/0010，但
  必须构建进 Debian Mesa 并在游戏内验证。
- **EAC / FEX-EAC**：`steam-fex-eac`、`eac-launch`、`fex-eac/` 构建/安装脚本和
  `steamac-fex-build.service` 单元改编自 StonkGuy/steamac。在客户机内构建打过补丁的 FEX
  并启动受 EAC 保护的游戏（例如 VRChat）尚未在本分支中验证。EAC/FEX 路径还需要在 Steam 中
  安装 Proton Experimental 和 Proton EasyAntiCheat Runtime。
- **GE-Proton 辅助工具**（`steamac-ge-proton`）：已检查 Python 语法；下载/安装流程
  尚未针对当前 GitHub 发行版资源进行端到端验证。
- **zram LZ4 + sysctl/THP 调优**：已检查内核配置和脚本安装；应测试 Debian 虚拟机上的
  运行时 swap/zram 行为。
- **VR**：本分支未实现。仅存在 `host/vrhost/include/vrlink.h` 和
  `guest/vr/include/steamac_vr_guest.h`；没有 VR 宿主、客户机运行时、Proton
  `vrclient` 补丁、负载或 UI。不支持 VR 游戏和 SteamVR。

## 限制

- **仅 KosmicKrisp，macOS 27+**：MoltenVK 已移除；启动器和客户机需要运行
  macOS 27 或更新版本的 Mac（除非为开发显式覆盖，否则会拒绝在较旧 macOS 上构建宿主）。
- **无桌面模式**：没有 Plasma 或通用桌面会话。客户机在 `gamescope`（DRM 后端、`--steam` 集成）
  下通过 Xwayland 运行 Steam Big Picture；旧版 `sway` 会话仅作为 `steamac.session=sway` 回退。
- **Gamescope 运行时**：来自 trixie-backports contrib 的 gamescope 3.16.22 arm64 软件包和
  Debian 会话接入已由脚本测试和映像构建覆盖；完整的 Big Picture 会话、叠加层以及 DXMT/gamescope
  交互仍需在 Mac 上进行端到端验证。
- **DXMT 安全**：启用 DXMT/wmtr（默认）时，客户机程序可以在 Mac 上的虚拟机进程中以你的
  用户权限执行代码。它不是虚拟机安全边界；请仅用于可信的客户机软件。DXMT 仍存在兼容性缺口
  （例如不支持流输出），并会在首次使用时进行着色器编译。
- **反作弊**：大多数阻止虚拟机的反作弊系统无法工作。ARM64 上的 EAC 是实验性的，依赖
  打过补丁的 FEX 兼容工具；其他内核级反作弊系统不受支持。
- **D3D12 / 着色器模型**：Metal 上的 vkd3d-proton 受 Apple GPU 特性限制（例如着色器模型一般
  为 6.0，或仅通过显式覆盖如内置标题默认值提供 6.6；没有原生 Vulkan 稀疏 3D 纹理）。首次
  着色器编译会导致卡顿。
- **音频**：virtio-snd → CoreAudio；声道映射在每次启动时固定，当 CoreAudio 报告扬声器布局时
  最多暴露 12 个声道。没有 Dolby Atmos 编码。5.1.2 已在上游工作的硬件上测试；
  7.1.4 仅由映射测试覆盖。
- **共享文件夹**：virtio-fs 不会把客户机限制在共享目录内；客户机中的 root 可以访问你的 Mac
  用户能读取的文件。不需要时请保持共享关闭。
- **仅手动更新**：没有 Sparkle 自动更新，客户机 rootfs 更新通过 设置 → 高级 → **更新 rootfs…**
  手动进行（重建 p1；保留 home）。崩溃报告、Sentry、游戏统计和自动更新检查均不存在；
  **报告问题** 只保存本地文件夹。
- **VR**：不支持（见上文）。
- **CI 中构建的并非全部经过启动测试**：CI 构建产物并运行宿主侧检查；端到端验证新的 Debian
  磁盘和实验性辅助工具需要启动虚拟机并运行相关游戏/场景。
