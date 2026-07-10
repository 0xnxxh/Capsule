# 工程架构

状态：MVP-0 Implemented
最后更新：2026-07-10

## 当前事实

仓库已包含 SwiftPM macOS app、core library、tests、packaging/launch/integration scripts 和发布证据。

MVP-0 已实现选择：

- macOS app UI 使用纯 SwiftUI，不使用 AppKit、`NSViewRepresentable` 或自定义窗口桥接。
- SSH 使用 Citadel 0.12.1 的 OpenSSH Ed25519 解析/认证 delegate 与 NIOSSH 0.3.6；Hostlight 管理 channel、trust、probe、timeout 和 cancellation。
- Terminal 不自研完整 VT emulator，优先使用成熟组件或外部终端 handoff。
- Docker 通过 SSH trust channel 执行远端 Docker CLI 或等价安全路径，不默认开放 Docker TCP API。
- Status 采集优先 Linux `/proc` 和标准只读命令。
- 官网直发版本优先；App Store 版本后置并单独维护能力矩阵。

## 模块边界

```mermaid
flowchart LR
  UI["SwiftUI UI"] --> VM["View Models"]
  VM --> HostStore["Host Store"]
  VM --> RemoteOps["Remote Operation Pipeline"]
  VM --> Audit["Audit Service"]
  RemoteOps --> SSH["SSH Client"]
  RemoteOps --> Probe["Remote Probe Runner"]
  RemoteOps --> Docker["Docker Command Runner"]
  RemoteOps --> SFTP["SFTP Transfer Runner"]
  SSH --> CredentialVault["Encrypted Credential Vault"]
  HostStore --> LocalDB["Local Encrypted Store"]
  Audit --> LocalDB
  Probe --> Snapshot["Host Snapshot Store"]
  Snapshot --> LocalDB
```

## MVP-0 工程范围

- App shell：三栏桌面布局、Host List、Host Detail Overview、Settings 和 Audit 入口。
- MetadataStore actor：原子保存非秘密 Host metadata、Credential References、Known Hosts、Snapshots、Audit 和 Settings。
- Credential References：业务层只持有 Vault entry 引用，不复制 secret。
- Encrypted Credential Vault：保存 SSH password、private key 和可选保存的 passphrase；用户 master password 不持久化，不使用 Apple Keychain。
- SSHProbeService：实现三种 auth、known host verification、timeout、cancellation 与 read-only probe；keepalive 不属于单次 MVP-0 probe 必需路径。
- Remote Probe Runner：只运行 allowlisted read-only commands。
- Host Snapshot Store：保存最后一次 snapshot 和采集错误。
- Audit Service：写入 MVP-0 Audit Record。
- Error Taxonomy：把底层错误映射到用户可理解状态。

## Remote Operation Pipeline

所有远程操作都必须经过统一 pipeline：

1. Validate：检查 Host、Credential Reference、Vault 解锁状态、Environment、feature gate。
2. Preview：对用户触发的 Remote Action 展示命令或操作摘要。
3. Confirm：危险动作、覆盖、破坏性操作必须确认。
4. Execute：执行有 timeout、cancellation、concurrency limit。
5. Parse：结构化输出，失败不得伪装成功。
6. Redact：日志和审计写入前清理敏感内容。
7. Audit：写入 Audit Record。
8. Surface：UI 显示成功、失败、unknown 或 Last-Known View。

Remote Probe 是特殊读操作：不要求用户每次确认，但必须 allowlisted、bounded、parsed、redacted、audited。

## 必做 spike

### SSH/SFTP library spike

必须证明：

- Password authentication。
- 未加密 private key authentication。
- passphrase-protected private key authentication。
- Private key 与 passphrase 从 Encrypted Credential Vault 安全读取，且不会进入 Host metadata、日志或 Audit Record。
- Known Host first-use。
- Known Host changed。
- Timeout。
- Cancellation。
- Keepalive。
- SFTP browse/upload/download/cancel/retry。

三种 SSH authentication 路径全部是 MVP-0 release gate。`ssh-agent` 可作为后续能力调研，但不能替代任一必需路径。如果某项必需能力无法稳定证明，MVP-0 不得标记完成。

### Encrypted Credential Vault spike

必须在实现前确定并记录：

- 成熟、受维护的密码学库；禁止自研加密原语。
- memory-hard password KDF、随机 salt、authenticated encryption 和版本化参数格式。
- Vault 文件权限、原子写入、损坏检测和备份恢复行为。
- Unlock、lock、change master password、credential add/update/delete 生命周期。
- Master password 不持久化；app 重启后必须重新解锁。
- 错误 master password、Vault 损坏、Credential Reference 缺失的显式错误分类。

具体库、算法与迁移格式必须通过 ADR 固化后才能进入实现。

### Terminal component spike

必须证明：

- 外部终端 handoff。
- 嵌入式终端渲染。
- 输入、复制、粘贴。
- Paste safety。
- Tabs 和 split view。
- Reconnect 或 keepalive。

MVP-0 不依赖嵌入式终端。

## 决策记录

Vault 持久化与密码学边界已固化在 `docs/adr/0001-encrypted-credential-vault.md`；SSH runtime 选择记录在 `docs/engineering/01-decision-log.md`。后续决策满足以下任一条件时升级 ADR：

- 影响持久化格式或迁移。
- 影响凭据、安全边界或隐私承诺。
- 影响跨模块接口。
- 影响分发渠道。
- 替换成本高。
