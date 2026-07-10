# 路线图

状态：Draft  
最后更新：2026-07-08

## 原则

PRD 中的 P0 是产品意图，不是一个工程批次。

开发按门禁推进：每个功能进入实现前，必须先具备需求规格、设计状态、安全规则、工程决策和 QA 验收位置。没有这些证据时，不进入实现。

## MVP-0：Safe Host Visibility

目标：先完成一个直接分发的 macOS 本地应用闭环，让用户能安全添加 Host、验证 SSH 信任、采集只读状态、离线查看最后快照，并审计关键事件。

包含范围：

- 直接下载分发，不把 Mac App Store 沙盒作为发布阻塞。
- Host CRUD：名称、地址、端口、用户名、Group、Tag、Environment、默认远端路径。
- Encrypted Credential Vault：凭据材料由 Hostlight 自有的本地加密 Vault 保存，用户通过 master password 解锁；不使用 Apple Keychain，业务数据库只保存 Credential Reference。
- SSH 连接：MVP-0 必须同时支持 password、无 passphrase 的 private key、带 passphrase 的 private key。SSH library spike 用于证明并落地全部三条路径，而不是从中择一。
- Known Host Verification：首次信任确认、变更警告、拒绝路径。
- Remote Probe：只读状态采集，Linux 优先，失败显示 unknown，不做 silent fallback。
- Host Snapshot：保存最近一次可用状态。
- Last-Known View：离线时可查看最近状态和采集失败原因。
- Audit Record：记录连接、认证失败、host key 决策、probe 生命周期、Last-Known View 访问、Credential Reference 生命周期。
- 三栏工作台基础：Sidebar、Host List、Host Detail Overview、Settings 入口、Audit Log 入口。

排除范围：

- Docker Actions。
- SFTP Transfer Job 队列。
- Command Snippets。
- Embedded Terminal tabs/splits。
- `~/.ssh/config` import，除非 file access 和解析规则已明确。
- 同步、团队 Vault、Jump host、Port forwarding、批量命令。

MVP-0 出口标准：

- 用户可以添加 2 台 Host，完成 SSH 信任确认，采集只读状态。
- 用户可以分别使用 password、private key 和 private key + passphrase 完成真实 SSH 认证。
- 用户可以在 10 秒内从列表识别异常 Host。
- 用户可以断网重开 app，看到 Last-Known View。
- 所有 MVP-0 Audit Record 类型可在 Audit Log 中查看。
- 凭据、服务器地址、用户名、命令输出、远端路径默认不上传。

## 后续门禁

| Gate | 功能 | 进入开发前必须具备 |
|---|---|---|
| Gate 1 | Host Overview hardening | Probe command contracts、刷新并发策略、错误分类、20 Host 验收。 |
| Gate 2 | Docker Management | 命令预览、超时、权限错误、非破坏性动作集合、审计字段、redaction。 |
| Gate 3 | Basic SFTP | 浏览、上传、下载、取消、重试、冲突处理、路径安全、审计字段。 |
| Gate 4 | SFTP Resume | 由 library spike 证明 pause、reconnect、app restart 后可 byte-accurate resume。 |
| Gate 5 | Command Snippets | 变量、风险等级、环境限制、确认、取消、输出保留、审计字段。 |
| Gate 6 | Terminal Workflow | 先支持外部终端 handoff；嵌入式终端需证明渲染、paste safety、keepalive、tabs/splits。 |
| Gate 7 | SSH Config Import | 支持 directives、unsupported warnings、sandbox 限制、duplicate merge rules。 |
| Gate 8 | App Store Matrix | ssh-agent、known_hosts、`~/.ssh/config`、本地 shell、文件访问和用户授权矩阵。 |

## P1

- 批量快捷命令，多 Host 并发执行。
- Jump host、ProxyJump、bastion。
- Port forwarding 管理。
- Docker compose project 识别与 compose logs/restart。
- iCloud 同步 Host metadata；Encrypted Credential Vault 默认不同步，任何 Vault 同步能力必须另立安全与迁移 Gate。
- 菜单栏 mini monitor。
- 会话布局恢复。
- SFTP 目录同步。

## P2

- Team Vault 与共享 Host。
- SSH certificate、FIDO2/security key 深度支持。
- Container shell。
- 容器文件浏览。
- 可视化历史趋势。
- 插件或脚本系统。
- Kubernetes 独立产品线评估。
