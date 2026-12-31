# 控制器

[English](../controllers.md) · [Русский](../ru/controllers.md) · **简体中文**

← [手册](README.md)

macOS 的 GameController 框架支持的任何控制器（Xbox、DualSense、DualShock 4、MFi……）
都会在 Debian 客户机中驱动一个手柄：首个连接的控制器，或在设置 → 操控 → 控制器中选择的
控制器为玩家 1，其余为玩家 2–4（见下文“多个控制器”）。该手柄不是 virtio-input
设备：启动器经 virtio-console 端口 `fx.pad` 发送给客户机的 root 服务
`fx-pad.service`（`fx-progress-agent pad`，端口出现时由 udev 启动），由它通过 uinput 创建。
因此虚拟机运行时它跟随 Mac：控制器连接时出现（Steam 显示“Controller Connected”），
其控制器断开时消失，类型也随之改变。
设置 → 操控 → 控制器 → **在 SteamOS 中显示为**（单次运行用
`--pad auto|xbox360|dualsense|dualshock4|steamcontroller`）：

- **自动**（默认）：与驱动它的控制器类型相同——DualSense（或 Edge）→
  DualSense，DualShock 4 → DualShock 4，其他 → Xbox 360 控制器；Steam Controller
  以本身身份进入客户机（见下文“Steam Controller 直通”）；
- **Xbox 360 控制器**：内核 `xpad` 驱动暴露的内容（`045e:028e`）；
- **DualSense** / **DualShock 4**：`hid-playstation` / `hid-sony` 为 USB 手柄暴露的内容
  （`054c:0ce6` / `054c:09cc`，版本 `0x8111`，按键按位置映射，数字 L2/R2 与模拟扳机并存）。
  Steam 的 SDL 将其映射为 PS5 / PS4 控制器并显示 PlayStation 图标；
- **Steam Controller**：Steam Controller 以本身身份进入客户机，其他控制器则驱动一个
  Xbox 360 控制器。

**Home / PS 按钮诊断。** 启动器请求 macOS 将此按钮留给客户机，但 macOS 可能覆盖该偏好。
如果通过 USB 可用而蓝牙不可用，请对比设置 → 操控 → 控制器中的实时 **Home** 指示器，
并在每种连接方式下按下和松开按钮。启动器日志会记录 GameController 是否暴露 Home、
其系统手势绑定、按钮与配置回调，以及 Home 事件是否已排队到客户机手柄端口；`pad state`
包含当前 Home 状态。这样可以区分宿主输入处理与客户机交付，而不会假定蓝牙失败就是 DualSense
直通的问题（DualShock 4 使用虚拟手柄）。`pad state` 还会列出一份被动的 HID 清单
（ID、名称、传输方式、用途以及每个设备被或未被路由的原因；被排除的设备绝不会被打开，也不会请求输入监控）
以及最新的 DualSense 摇杆、原始运动传感器和触摸快照及其年龄（STEAMAC-8R/8V）。

**振动。** 该手柄具有 `FF_RUMBLE`，与真实驱动一样，因此 SDL 和 Steam 可以让它振动——游戏
通过 Steam Input 经 Steam 的虚拟 Xbox 手柄到达它。uinput 把回放交给用户态驱动：`fx-pad`
实现内核的 ff-memless 规则（延迟、时长、重复次数、重新上传、效果叠加），并将合成的强度
`rumble <strong> <weak>` 发送给启动器，由启动器通过 GameController 触觉播放：强马达在左握把，
弱马达在右握把（没有分开握把的控制器上各处使用同一强度）；虚拟机挂起时不振动。
端口协议：`guest/progress-agent/src/pad.rs`。触摸板、陀螺仪、光条和自适应扳机是真实控制器
的 HID 特性，此 evdev 设备不携带它们。

**DualSense 直通。** 当 DualSense（或 Edge）驱动手柄且在客户机中显示为 DualSense 时，
设置 → 操控 → 控制器 → **直通 DualSense**（默认开，立即生效）会把控制器本身交给客户机，
而不是 uinput 手柄。启动器将其作为原始 HID 设备打开（IOHIDManager，但不独占：GameController
仍可选择它并唤醒睡眠中的客户机），`fx-pad` 通过 `/dev/uhid` 重建它：相同的报告描述符、
厂商/产品 ID，以及 USB 或蓝牙总线。客户机的 `hid-playstation` 驱动像对待插入的控制器一样
绑定它（手柄、触摸板、运动传感器、光条与玩家 LED、静音 LED），Steam 在 `/dev/hidraw*` 上
使用自己的 HIDAPI DualSense 驱动，因此 Steam Input 获得触摸板、陀螺仪和静音按钮，并自行
驱动振动、光条和自适应扳机。输入报告原样发往客户机（`hid-input`）；输出报告、GET_REPORT
和 SET_REPORT 发回控制器（`hid-output`、`hid-get` / `hid-get-reply`、`hid-set` /
`hid-set-reply`，十六进制，报告 ID 在前）。当客户机跟不上时，较旧的输入报告会被丢弃而不是排队：
每份报告都携带完整状态。A/B 互换和摇杆死区不适用于直通的控制器。GameController 不会说明
控制器对应哪个 HID 设备：连接多个 DualSense 时，直通找到的第一个。没有 `caps hid` 的旧版
客户机层仍会获得 uinput 手柄。

**通用 HID 摇杆和手柄。** **自动** 还会将 GameController 未发布的 Generic Desktop（用途页 1）
Joystick（4）和 Game Pad（5）设备以本身身份直通：例如 DJI FPV Remote Controller 2
（`2ca3:1020`）和 Spektrum SLT6（`35cf:04fb`）。现有的原始 HID/uhid 路径保留描述符、ID 和
报告；客户机的 `hid-generic`、SDL 和 Steam 负责布局与校准。这不是 Xbox 模拟：请在
Steam/Steam Input 中配置设备，而不是启动器的实时 GameController 输入测试、A/B 互换或死区。
需要带有 `caps hid` 的当前客户机层。多轴控制器（8），如 SpaceMouse，默认刻意不匹配。

每个设备占用最低的、空闲且客户机服务支持 HID 的可用玩家，与 GameController 和 Steam Controller
共享四个玩家位置（将 **Virtual controller** 设为 2–4 以启用玩家 2–4）。空闲时保持其玩家位，但会让位给
GameController 控制器并移到下一个空闲玩家，若无可用玩家则等待。BLE Steam Controller
的预留保持粘性，不会被挤走。通用设备无法在没有 `caps hid` 的旧客户机上预留玩家，也无法
唤醒挂起的虚拟机。将 **Virtual controller** 设为 Off（`--gamepads 0` / `--no-gamepad`），或选择明确的 **在 SteamOS 中显示为**
类型可停止通用发现和直通。`pad state` 列出每个通用控制器的名称、VID/PID、注册表 ID 和
预留玩家。

为避免重复输入，通用 HID 只有在 `GCController.supportsHIDDevice` 为真（按 HID 注册表 ID 缓存）
**并且** 已发布的 `GCController.controllers()` 条目具有与 HID 产品、制造商或
“制造商 产品”完全匹配的 `vendorName` 或 `productCategory` 时才归 GameController 所有
（忽略大小写并折叠空白）。没有公开的控制器到 HID 的关联；这是名称匹配，不是猜测 VID/PID。
支持的设备发现后会保持未打开等待 **2 秒** 以便异步发布；若无匹配的控制器，它们随后作为
通用 HID 直通，包括 macOS 声称支持时的 DJI C5。之后匹配的 GC 连接会在玩家分配前释放通用
路径；断开它则重新提供该 HID 设备。每次保持、接受或 GC 所有导致的跳过/释放都会在每个过渡
记录一次，包含 VID:PID 与产品名。DualSense 和 Valve 设备保留现有路径。
发现使用独立设备的 IOHIDManager：匹配不会打开无关设备，也不会请求输入监控。普通摇杆/手柄
集合不需要该权限；带有键盘/鼠标/触摸板集合的复合控制器可能需要，且只有打开被接受的控制器
时才会请求。Apple 在 [IOHIDDevice](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDFamily/IOHIDDevice.cpp)
中标记了这些集合；其 [device plugin](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDLib/IOHIDDeviceClass.m)
在打开时请求访问权限，而非在用途匹配时。

**Steam Controller 直通。** 当 **在 SteamOS 中显示为** 为自动或 Steam Controller 时，
Steam Controller（2026）通过相同的 uhid 路径以本身身份进入客户机，因此 Steam 用自己的驱动
驱动其触摸板、陀螺仪、背键和触觉反馈。单独使用时它是玩家 1；将 **Virtual controller** 设为 2 或以上时，
Steam Controller 紧邻另一个控制器（例如玩家 1 的 DualSense）会占据下一个空闲玩家，而不是被丢弃：
- 通过蓝牙 LE 连接到 Mac（`28de:1303`）：以自身 ID 和蓝牙总线直通。GameController 不显示它，
  因此不需要 GameController 控制器，也无法唤醒睡眠中的客户机（虚拟机挂起时 HID 输入会被丢弃）；
- 通过 USB 插入 Mac（`28de:1302`）：以自身 ID 和 USB 总线直通，具有与蓝牙相同的输入监控要求。
  当一个 USB 控制器可以明确匹配到其 GameController 替身时，HID 保留该玩家的槽位，无需额外的
  Xbox 360 手柄；BLE 直通不会抑制其他 GameController 手柄。在直通且虚拟机运行期间，启动器
  独占打开它（`SeizeDevice`）：与 GameController 共享打开会导致功能报告 1（Steam 的命令通道）
  STALL，Steam 的重试每 1–2 秒切断一次输入。持有时，控制器的鼠标和键盘（lizard 模式）及其
  GameController 输入在 Mac 上不可用，其他应用会得到独占访问错误。虚拟机挂起或停止、控制器
  未直通，或 macOS 拒绝（会记录日志）时，它保持共享打开。虚拟机挂起时 HID 输入会被丢弃，
  但挂起会释放独占打开，因此按键可以通过其 GameController 替身唤醒睡眠中的客户机
  （不会在客户机中创建 Xbox 手柄）；
- 通过其 Puck（`28de:1304`）：Puck 的接口 2–5 是控制器槽位，带有控制器自身的报告描述符。
  SDL 和 Steam 仅按 USB 接口编号获取 Puck 的控制器，而 uhid 设备没有该编号，因此携带控制器
  状态的槽位作为有线 Steam Controller（`28de:1302`，USB 总线）进入客户机；连续 2 秒没有
  控制器状态的槽位会被移除（控制器关闭、移到另一槽位或改用蓝牙），Puck 的 GameController
  手柄（如果有）则重新成为普通手柄。无线状态绝不会延长超时，Disconnect 状态会立即移除槽位。
  每个活动槽位都可以像蓝牙控制器一样预留玩家。为避免重复的 Xbox 360 手柄，启动器按连接顺序
  配对槽位与 GameController 发布（GameController 不暴露匹配槽位），仅当 HID 槽位获得玩家时
  才抑制对应发布。直通的槽位像 USB 控制器一样独占打开，并在虚拟机挂起时恢复共享。
  如果 macOS 通过 GameController 发布 Puck 控制器，按键仍可唤醒睡眠中的客户机；
  唤醒处理程序不会在客户机中创建 Xbox 手柄。

当客户机宣布关机或重启时，启动器释放独占打开。如果只有客户机的手柄服务意外停止，macOS 无法
看到客户机侧端口关闭，因此设备可能保持独占，直到服务再次发送 `hello`、虚拟机挂起或虚拟机停止。

它的报告描述符包含键盘和鼠标集合（控制器的桌面模式），因此 macOS 仅在系统设置 → 隐私与安全性
→ **输入监控** 中授权后才打开它：启动器会请求该权限，并在授予后立即打开设备
（`hid passthrough: Input Monitoring granted, reopening the HID manager`）。
设置 → 操控 → 控制器会在控制器需要此权限时显示警告，并带有 **Mac 输入监控设置…** 按钮，
用于请求访问权限并打开相应的系统设置面板。该警告仅在 Steam Controller 或通用 HID 匹配启用时
显示。如果已启用访问权限但控制器仍不可用，请重新启动启动器。
macOS 返回蓝牙 LE Steam Controller 的 64 字节功能报告 1（Steam 的命令通道）时会返回 65 字节，
因此只有该控制器的蓝牙 GET_REPORT 缓冲区比描述符大小留有余量；USB DualSense 得到恰好等于
描述符的大小（其固件报告 32 在 1.9.9 中带余量时超时，STEAMAC-84）。断开的控制器通过启动器
持有的设备引用移除，因此通过 USB 或蓝牙重新连接会直通新设备。释放设备还会注销其输入和移除
回调：IOHIDDevice 在关闭后保留它们，交给 GameController 再交回的通用控制器会通过同一引用
重新打开（STEAMAC-CV：已释放包装器的回调导致虚拟机崩溃）。
在客户机中通过 Steam 更新直通 Steam Controller 的固件不会完成（在 Puck 和 USB 上均可见）。
请在虚拟机未运行时在 Mac 上用 Steam 更新。

**多个控制器。** 设置 → 操控 → 控制器 → **Virtual controller** 可选择 0（Off）到 4 个虚拟手柄，
即在下次启动时创建相应数量的 `fx.pad` 端口（默认 1）。每个端口会启动一个客户机手柄服务，因此端口越少，
客户机进程也越少。设为 2–4 后，更多已连接的控制器成为玩家 2–4，各自在客户机中拥有自己的手柄，用于本地合作。每个玩家都有
一个 virtio-console 端口：玩家 1 使用 `fx.pad`（如上），以及 `fx.pad2` … `fx.pad4`，
各自由以其端口命名的 `fx-pad@.service` 实例提供（相同的 `fx-progress-agent pad`，带
`FX_PAD_PORT`，由 udev 启动），因此每个端口上的协议对每个玩家都相同，手柄的振动在驱动它的
控制器上播放。玩家的客户机服务发送 `hello` 后才会获得控制器：没有 `fx-pad@.service` 的
客户机层保持单个手柄。设置中选择的控制器为玩家 1，除非蓝牙 LE Steam Controller 已占据该玩家。
玩家保持其控制器直到断开（其他玩家不会上移），重新连接的控制器占用第一个空闲玩家。
蓝牙 LE Steam Controller 也保持其玩家位：较低玩家的断开不会让它上移，新连接的 GameController
控制器也不能挤走它。断开 BLE 控制器会释放其玩家；重新连接时占用最低的空闲可用玩家。
**在 SteamOS 中显示为** 设置默认值。在每个玩家卡片中可以测试按键、摇杆和扳机，并在该控制器
断开前为其选择不同的客户机手柄类型。**默认** 恢复共享设置。`--pad` 为会话固定类型。
A/B 互换和死区仍为全局共享。只有物理 DualSense 显示直通复选框。只有玩家 1 的 DualSense 会被
直通，且当其他玩家的控制器也是 DualSense 时不会直通（GameController 不会说明哪个 HID 设备
属于谁）：此时两者都获得 uinput 手柄。Steam Controller 会在任何空闲可用玩家上直通（见上文）。
**Virtual controller** 为 1 时：仅使用玩家 1；BLE Steam Controller 不会挤走已有的 GameController 控制器，新的
GameController 控制器在 BLE 已占据该玩家时会等待。

`--control-fifo` 测试命令：`pad on`（没有控制器的手柄，`--input-selftest` 使用）、
`pad off`、`pad test`（A + 左摇杆）——各命令接受玩家编号（`pad on 2`；未给出则为 1）——
以及 `pad state`（客户机的手柄、上次振动强度、客户机是否接受 HID 设备、已连接的 DualSense
和 Steam Controller，以及已直通的输入报告）。
