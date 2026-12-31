# 报告问题

[English](../report-a-problem.md) · [Русский](../ru/report-a-problem.md) · **简体中文** · [日本語](../ja/report-a-problem.md)

← [手册](README.md)

如果出现问题，请从启动器保存报告：**帮助 → 报告问题…**、设置 → 通用中的
**报告问题…**按钮、卡住卡片上的**报告…**链接，或虚拟机意外退出后
“意外停止”窗口中的**报告…**按钮。

报告**保存在本机 Mac 上**；应用不会上传任何内容。如需让开发者调查问题，请将报告文件夹
附加到本分支（`taisan11/steamac-debian`）的 GitHub issue。

对话框包含描述（你做了什么、期望什么、实际发生了什么）和复选框：

- **包含启动器日志**（默认启用）——本次会话中来自启动器、libkrun、virglrenderer 和
  KosmicKrisp 的消息（最近约 2 MB）以及 `perf:`/`stall:` 行；`/Users/<name>` → `~`、用户名
  和计算机名、电子邮件地址和 IP 地址会被脱敏。
- **包含客户机日志**（默认启用）——客户机控制台以及客户机代理收集的 `guest-logs.tar.gz`
  归档（journal、dmesg、Steam/Proton 日志等；可识别的 Steam ID、账户名和电子邮件地址会被移除）。
- **包含虚拟机窗口截图**（默认关闭；可能显示你的 Steam 账户名）。

始终包含：应用、macOS 和库版本、Mac 机型、GPU、磁盘大小和启动器设置
（绝不包含密码或钥匙串项目）。

报告文件夹写入 `~/Library/Logs/es.fxgam.steamac/reports/<date>-<id>/`。
