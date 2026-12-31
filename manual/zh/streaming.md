# 网络与远程畅玩

[English](../streaming.md) · [Русский](../ru/streaming.md) · **简体中文** · [日本語](../ja/streaming.md)

← [手册](README.md)

## 局域网联网与 Steam Remote Play

普通联网使用 gvproxy 用户态 NAT（客户机中为 `192.168.127.2`）；局域网广播不会穿过该 NAT。
**设置 → 高级 → 局域网 Remote Play**（下次启动生效），或 `--lan-remote-play`，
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
