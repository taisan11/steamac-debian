# 挂起与睡眠

[English](../suspend-and-sleep.md) · [Русский](../ru/suspend-and-sleep.md) · **简体中文** · [日本語](../ja/suspend-and-sleep.md)

← [手册](README.md)

## 挂起

**方式：** 设置 → 通用 → “关闭窗口时” → **挂起**——之后关闭窗口会挂起虚拟机而不是关机；
或使用 **FX Steam Launcher → 挂起**（Ctrl+Cmd+S，客户机持有键盘时也可用）。
`krun_vmm_handle_pause`（libkrun 补丁 0011）停止所有 vCPU 和客户机音频，窗口隐藏，菜单栏出现
⏸ 图标：“SteamOS 已挂起”、挂起时间及使用的内存量、**恢复**、**关闭 SteamOS**。
挂起的虚拟机不占用 CPU（~0%）；Mac 可以睡眠。

**恢复：** 点击程序坞图标、重新启动应用（Finder、`open`、`open -a`）、使用菜单栏图标，
或从菜单中选择 **恢复**。窗口返回（如果当时是全屏则包括全屏模式），鼠标捕获恢复；
“正在恢复…”进度胶囊会保持到第一个新的客户机帧（若客户机 GPU 空闲，如静态 Steam 界面，0.5 秒；
最长 2.5 秒）。如果任何虚拟 CPU 无法准备恢复，虚拟机会停止而不是以不一致的时钟运行。
未保存的进度会丢失。挂起前请保存游戏。

**时钟：** 客户机的单调时钟看不到暂停（libkrun 像 QEMU 一样移动虚拟定时器）——看门狗不会触发。
恢复后立即由 `fx-clock-sync.service` 设置墙上时钟（客户机层中的 root 服务，使用
`fx-progress-agent clock-sync`，端口出现时由 udev 启动）：启动器将其时间作为 `time <unix_ns>`
写入 virtio 端口 `fx.clock`；服务仅调整 CLOCK_REALTIME（`clock_adjtime(ADJ_SETOFFSET)`，
仅向前，且仅在落后超过 1 秒时）。调整后，timesyncd 会自行同步。

**退出：** 挂起时按 Cmd+Q / 程序坞 → 退出会询问“SteamOS 已挂起”：**关闭 SteamOS**
（客户机恢复并正常关机）或 **取消**（保持挂起）。注销、重新启动和关闭 Mac 不会询问。

**限制：** 状态仅存在于 FX Steam Launcher 运行期间的内存中——不会保存到磁盘（客户机内存和
宿主 GPU 状态——virglrenderer、KosmicKrisp、Metal——不会被序列化）。退出应用、应用崩溃、
注销或关闭 Mac 都是普通的虚拟机停止；未保存的游戏进度会丢失。挂起期间所有客户机内存保持
占用。客户机网络连接（在线游戏、下载）可能在长时间暂停后断开并重新连接。

## 客户机睡眠

Steam → 电源 → **睡眠**、Steam 的空闲自动睡眠（设置 → 电源 → “睡眠时间”，默认 1 小时），
以及客户机中的 `systemctl suspend` 都不会让客户机内核真正睡眠（虚拟机中没有可被 s2idle 唤醒的
东西）。客户机层将 `systemd-suspend.service` 中的 `ExecStart`（以及
`systemd-suspend-then-hibernate` / `systemd-hybrid-sleep` 同理；休眠在 `sleep.conf.d` 中禁用）
替换为 `fx-progress-agent sleep`：它运行 `system-sleep` 钩子（`pre`），向 virtio 端口 `fx.sleep`
写入 `sleep <action> <token>` 并等待响应。启动器挂起虚拟机（`krun_vmm_handle_pause`，与挂起
相同——CPU ~0%，Mac 可以睡眠），但窗口保持打开：一张“SteamOS 正在睡眠”卡片覆盖在画面上。
点击、按键、手柄按键或程序坞图标会将其唤醒：调用 `krun_vmm_handle_resume`，向客户机发送
`wake <token> <unix_ns>`，该命令调整墙上时钟（与 clock-sync 相同），运行 `post` 钩子，然后退出
——logind 发送 PrepareForSleep(false)，Steam 唤醒；“正在唤醒…”进度胶囊保持到第一帧。
唤醒客户机的点击或按键不会穿过传给客户机。

睡眠期间关闭窗口遵循“关闭窗口时”：挂起会隐藏窗口（之后恢复也会唤醒它）；关闭 / Cmd+Q
会唤醒客户机，并在客户机的睡眠任务结束后按一次电源键（`awake <token>`；logind 在任务运行期间
忽略该按钮）。没有该端口时（`--headless`、旧启动器），客户机睡眠会失败而不是进入睡眠。

使用 `--control-fifo` 测试：`close`、`suspend`、`resume`（也会唤醒睡眠中的客户机）、
`reopen`、`quit`、`wake`（类似唤醒 Mac）、`quit-prompt shutdown|cancel|dump PNG`、
`status open|close|dump PNG|item TITLE`。
