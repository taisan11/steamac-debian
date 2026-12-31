# 串流与远程畅玩

[English](../streaming.md) · [Русский](../ru/streaming.md) · **简体中文** · [日本語](../ja/streaming.md)

← [手册](README.md)

## 局域网联网与 Steam Remote Play

普通联网使用 gvproxy 用户态 NAT（客户机中为 `192.168.127.2`）；局域网广播不会穿过该 NAT。
**设置 → 网络与串流 → 局域网 Remote Play**（下次启动生效），或 `--lan-remote-play`，
启用启动器侧的发现中继与同端口转发：从 Mac 到客户机的 UDP **27031–27036**、
TCP **27036–27037**。它默认**关闭**：启用后会向其他机器暴露 Steam 的 Remote Play 服务，
与 SSH 无关。`--no-lan-remote-play` 在单次启动中禁用；关闭网络也会禁用它。

请在 macOS 中允许**本地网络**权限，并在 Mac/客户机防火墙中允许传入流量。Steam Link 与 Mac
必须位于**同一 IPv4 子网**（不支持 Wi-Fi 客户端隔离、访客网络、VLAN、路由发现和仅 IPv6 的
局域网）。在客户机 Steam 中启用 Remote Play；手动配对时请使用 Mac 的局域网地址，而不是
`192.168.127.2`。Steam Link 无法唤醒挂起的虚拟机：请先从 Mac 窗口、程序坞图标或控制器唤醒，
再重新连接。启动器日志包含中继状态与计数器、gvproxy 的实时转发和日志，以及客户机的地址、
路由和监听套接字。

如果 Mac 自己的 Steam 客户端占用了这些端口，请退出它：启动器绝不共享或抢占 UDP 27036，
会将冲突记录为 `remote-play: disabled for this boot`，并回滚其转发。Mac Steam 客户端自己的
UDP 27036 广播不会转发回客户机。

中继保留 Steam 客户端身份和未知 protobuf 字段，将状态地址提示替换为 Mac 的局域网 IPv4 地址，
并保留端口，因为转发使用相同的端口号。客户机状态通告每五秒通过真实发现查询刷新
（gvproxy 不导出未经请求的客户机子网广播）；Steam 不回应时不会编造状态。Steam 可能不会通告
已注销的主机。
`--selftest-remote-play` 无需启动虚拟机即可检查数据包解析和地址重写。
对于真实局域网探测（在 Mac 或第二台机器上），运行
`python3 scripts/test/remote-play-discovery.py --bind <LAN-IP> --broadcast <subnet-broadcast> --expect-host <Mac-LAN-IP>`。
它使用临时端口，打印实际的 Steam 回复和重写后的地址，如果没有主机回应则失败；它不声称
配对或串流成功。
协议参考：[Valve 的 Remote Play 网络设置](https://help.steampowered.com/en/faqs/view/3E3D-BE6B-787D-A5D2)、
[Steam 远程客户端 protobuf](https://github.com/SteamDatabase/Protobufs/blob/master/steam/steammessages_remoteclient_discovery.proto)，
以及 [发现信封封装](https://github.com/OpenSourceLAN/steam-discover/blob/master/listener.js)。

## 使用 Moonlight 串流

**设置 → 网络与串流 → 启用 Moonlight 串流** 会立即开启内置的 GameStream 宿主；它默认**关闭**，
且仅在窗口模式的虚拟机进程中可用。在可信局域网的另一台设备上安装
[Moonlight](https://moonlight-stream.org/)，允许 macOS 的**本地网络**访问和传入连接，并在
Moonlight 中选择此 Mac（或手动添加 Mac 的局域网地址）。在 Mac 上的配对窗口中输入该设备显示的
四位 PIN，然后在 Moonlight 中启动客户机会话。

**Moonlight** 分区显示宿主/会话状态以及已配对设备及其配对日期。**撤销访问权限** 会移除设备
的访问权限并结束其当前串流；它必须重新配对。**结束串流** 会断开当前会话而不撤销权限。
禁用串流会关闭监听器并结束会话。虚拟机挂起或客户机睡眠也会停止串流并关闭监听器；恢复后若
设置仍启用，它们会重新开启。当客户端正在串流时，启动器的后台游戏暂停偏好不会冻结游戏。

启用时 Mac 监听 TCP **47984、47989**，会话期间监听 TCP **48010** / UDP **47998–48000**；
Bonjour 发现使用 **_nvstream._tcp**。请勿将这些端口暴露到公网。这与
**网络与串流 → 局域网 Remote Play** 相互独立，不需要 Steam Link、客户机 Steam Remote Play
或虚拟显示器。

串流包含客户机显示画面（包括可见的 DXMT 游戏层）和客户机播放音频——不包括 Mac 桌面、
启动器覆盖层或麦克风。使用 H.264 / 受支持的硬件 HEVC 和 Opus，无需屏幕录制权限或音频回环
驱动。Moonlight 请求的分辨率暂时拥有客户机显示（在虚拟机最大值内使用偶数尺寸）；结束串流
会恢复窗口大小，若“客户机显示跟随窗口大小”关闭，则恢复先前的客户机分辨率。一次只有一个
客户端串流。键盘、鼠标、触摸即鼠标和控制器控制同一个运行中的客户机；本地和远程输入共享它。
会话期间 Moonlight 控制器优先于 Mac 控制器占据最前面的玩家槽位；关闭 **更多控制器** 时，
Mac 控制器会等待串流结束。之后 Mac 控制器恢复其通常的槽位。

Moonlight 会将 PS3、PS4 和 PS5 控制器报告为同一种 PlayStation 类型，且没有可靠的型号标识。
客户机将它们全部显示为 DualSense，即使对 PS3 或 PS4 控制器也显示 PS5 按键图标。这改变的是
报告的型号，而非支持的按键。

不提供 HDR、原生笔/触摸或视频加密；请使用可信局域网。
`--selftest-stream` 无需启动虚拟机即可运行组件协议/媒体检查。
