# Vulkan 驱动、DXMT 与兼容性

[English](../vulkan-drivers.md) · [Русский](../ru/vulkan-drivers.md) · **简体中文** · [日本語](../ja/vulkan-drivers.md)

← [手册](README.md)

## 图形路径

| 路径 | 何时使用 | 工作方式 |
|---|---|---|
| **DXMT**（Windows D3D11/10 的默认路径） | `Allow DXMT` 默认开启；按游戏配置可选择 DXMT | DXMT 的 `d3d11`/`dxgi`/`d3d10core` + `winemetal` 经 virtio-gpu（wmtr）与 Mac 上虚拟机进程内的 `libwmtr_host.dylib` 通信，后者直接在 Metal 上呈现 `CAMetalLayer` |
| **Vulkan → Venus → KosmicKrisp** | `Allow DXMT` 关闭，或按游戏配置选择 Vulkan | 客户机 Vulkan/DXVK/vkd3d-proton → Venus ICD → virglrenderer → KosmicKrisp（Metal 4 上的 Mesa） |
| **GPTK / Neptune**（可选，实验性） | 按游戏配置选择 GPTK（或 `--gptk PATH`）；需要 Rosetta 和 Proton 11 ARM64 | Apple 的 `D3DMetal.framework`（由用户提供）经 Neptune/D3DMetal 适配器 |

**KosmicKrisp 是唯一的宿主 Vulkan 驱动。** 本分支已移除 MoltenVK；
不支持 `--vulkan-driver moltenvk` 和旧的驱动选择器。宿主必须运行 macOS 27
或更新版本。KosmicKrisp 位于 `host/kosmickrisp/`（Mesa 26.3.2 @ `959338a` 加本地补丁），
运行时由 virglrenderer 通过 `VKR_VULKAN_DRIVER=@rpath/libvulkan_kosmickrisp.dylib` 加载。
启动覆盖层将其记录为 `Venus → KosmicKrisp`。

宿主在初始化 Metal 前检查 Metal 的模块缓存是否可写；若不可写，则将 Metal 重定向到
`~/Library/Caches/es.fxgam.steamac/metal-compiler` 并记录该决定。失败的宿主管线在 virglrenderer
中变为占位符（丢弃绘制/分发），而不是把 `VK_NULL_HANDLE` 传给客户机。

切换 Mesa/KosmicKrisp 版本会改变 Venus 管线缓存 UUID，因此更新后首次启动会重建着色器缓存。

## DXMT 详情

- DXMT 在 `host/dxmt/` 中从固定源码加补丁构建，包含静态 LLVM 15、airconv 以及
  x86-64 和 ARM64EC 两种负载（`guest/layer` 将其安装到 `/usr/lib/steamac/dxmt/`）。
- Steam 启动前，`steam-dxmt-tool` 在已安装的 Proton 之上创建精简的兼容工具：
  基于 **Proton 11.0 (ARM64)** 和 ARM64EC 负载的 **SteamMac DXMT (ARM64EC)**，以及
  基于 **Proton 10.0** 和 x86-64 负载的 **SteamMac DXMT (x86-64)**。这些工具使用指向
  已安装 Proton 的符号链接，因此 Proton 更新会自动生效。
- 允许 DXMT 时，`steam-compat-default` 将符合条件的 Windows 游戏映射到匹配的 DXMT 工具
  （有 ARM64EC 时使用 ARM64EC，否则 x86-64）。符合条件的标题是已安装的 Windows 游戏
  （`libraryfolders.vdf`/`appcache`），排除用户自行选择了 Steam 兼容工具的标题。
  绝不使用 `0` 通配符。关闭 DXMT 会在下次 Steam 启动时移除这些映射。
- `steam-gfx-path` 恢复旧版层原地替换的 Proton 文件。
- 原生 Vulkan 和 D3D12（vkd3d-proton）仍走 Venus。DXMT 用于 D3D11/D3D10（不含 D3D9）。
  DXMT 不支持流输出并存在其他兼容性缺口；首次使用时会进行 Metal 着色器编译。
- **安全：** 启用 DXMT 后，客户机程序可以在 Mac 上的虚拟机进程中以你的用户权限运行代码。
  执行器及 DXMT 的原始宿主地址协议不是虚拟机安全边界。请仅对可信的客户机软件启用。

`wmtr_host.m` 还实现宿主 DXMT 帧率限制：当设置 → 显示 → **游戏帧率限制** 已设置
（或后台帧率限制生效）时，将 `steamac_game_present_interval` 传给
`presentDrawable:afterMinimumDuration:` 用于 DXMT 呈现。

## 按游戏 GPU 身份

设置 → 游戏（按游戏配置）→ **GPU 身份** 将 `STEAMAC_GPU_VENDOR=amd|nvidia` 写入
配置的启动环境。Steam 启动前，`steam-title-defaults` 将其转换为 `DXVK_CONFIG` 和
`DXMT_CONFIG` 条目：

- `amd`：`dxgi.customVendorId=1002;dxgi.customDeviceId=73bf;dxgi.customDeviceDesc="AMD Radeon RX 6800 XT"`
- `nvidia`：`dxgi.customVendorId=10de;dxgi.customDeviceId=2484;dxgi.customDeviceDesc="NVIDIA GeForce RTX 3070"`

Venus 客户机驱动补丁 `guest/mesa/patches/0009-venus-per-game-gpu-identity.patch` 还使
Vulkan 物理设备在进程设置了 `STEAMAC_GPU_VENDOR` 时报告该 PCI 厂商/设备/名称（底层设备 UUID
仍保留用于适配器匹配）。更改 Mesa 补丁后请重建 Debian Mesa（`scripts/debian/build-mesa.sh`）。

## DOOM Eternal 与标题默认值

- 补丁 `guest/mesa/patches/0010-venus-DOOM-Eternal-optional-device-features.patch` 在 Venus 上
  规范化 DOOM Eternal 的可选设备功能请求。
- `/usr/lib/steamac/doom-eternal` 直接启动 `DOOMEternalx64vk.exe` 而不是可选的 idTech
  启动器，默认 `STEAMAC_GPU_VENDOR=amd`，并设置 `VN_PERF=no_async_set_alloc`，使宿主处理
  帧池的采样器分配。`steam-title-defaults` 将该包装器安装为 DOOM Eternal (782330) 的启动
  选项，同时保留用户修改。
- `steam-title-defaults` 还保存龙之信条 2 和 PRAGMATA 的内置 VKD3D 启动选项默认值，
  按 Venus 设备通告的功能进行功能门控。

## 可选 GPTK（D3DMetal）

`host/virglrenderer` 包含 Neptune/D3DMetal 适配器（使用 `./build.sh d3dmetal` 构建；
需要用户自行安装的 `D3DMetal.framework`，不随附分发）。可通过 GPTK 配置或 `--gptk PATH`
按游戏启用；它需要 Rosetta 和 Proton 11 ARM64。开关见[设置](settings.md)。

## 已知图形限制

- 在 KosmicKrisp 上 D3D12 功能级别一般为 12_0（vkd3d-proton）；着色器模型通常为 6.0，
  对检查它的标题可使用显式覆盖如 `VKD3D_SHADER_MODEL=6_6`。Apple GPU 不保留非规格化数，
  因此无法原生提供 SM 6.2+。
- Metal 上不支持稀疏 3D 纹理；某些平铺资源行为也不同。
- 不支持 `logicOp`；zink 会发出警告。
- 本分支不支持 VR（尚无 VR 宿主/运行时/Proton `vrclient` 集成）。
