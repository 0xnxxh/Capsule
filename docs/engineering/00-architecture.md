# 工程架构

状态：Draft  
最后更新：2026-07-08

## 当前事实

仓库当前仅包含文档，没有应用代码、构建系统或依赖清单。

技术假设来自产品文档，不等同于已选型：

- macOS app 优先考虑 SwiftUI，并允许必要的 AppKit escape hatches。
- SSH/SFTP 必须复用成熟库。
- Terminal 不自研完整 VT emulator，优先使用成熟组件或外部终端 handoff。
- Docker 通过 SSH trust channel 执行远端 Docker CLI 或等价安全路径，不默认开放 Docker TCP API。
- Status 采集优先 Linux `/proc` 和标准只读命令。
- 官网直发版本优先；App Store 版本后置并单独维护能力矩阵。

## 模块边界

```mermaid
flowchart LR
  UI["SwiftUI/AppKit UI"] --> VM["View Models"]
  VM --> HostStore["Host Store"]
  VM --> RemoteOps["Remote Operation Pipeline"]
  VM --> Audit["Audit Service"]
  RemoteOps --> SSH["SSH Client"]
  RemoteOps --> Probe["Remote Probe Runner"]
  RemoteOps --> Docker["Docker Command Runner"]
  RemoteOps --> SFTP["SFTP Transfer Runner"]
  SSH --> Keychain["Keychain / Credential Source"]
  HostStore --> LocalDB["Local Encrypted Store"]
  Audit --> LocalDB
  Probe --> Snapshot["Host Snapshot Store"]
  Snapshot --> LocalDB
```

## MVP-0 工程范围

- App shell：三栏桌面布局、Host List、Host Detail Overview、Settings 和 Audit 入口。
- Host Store：保存非秘密 Host metadata。
- Credential References：业务层只持有引用，不复制 secret。
- SSH Client spike：确认 auth、known host verification、timeout、cancellation、keepalive。
- Remote Probe Runner：只运行 allowlisted read-only commands。
- Host Snapshot Store：保存最后一次 snapshot 和采集错误。
- Audit Service：写入 MVP-0 Audit Record。
- Error Taxonomy：把底层错误映射到用户可理解状态。

## Remote Operation Pipeline

所有远程操作都必须经过统一 pipeline：

1. Validate：检查 Host、Credential Reference、Environment、feature gate。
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

- SSH key。
- Password。
- Passphrase。
- ssh-agent。
- Known Host first-use。
- Known Host changed。
- Timeout。
- Cancellation。
- Keepalive。
- SFTP browse/upload/download/cancel/retry。

如果某能力无法稳定证明，就不能写入对应 release gate。

### Terminal component spike

必须证明：

- 外部终端 handoff。
- 嵌入式终端渲染。
- 输入、复制、粘贴。
- Paste safety。
- Tabs 和 split view。
- Reconnect 或 keepalive。

MVP-0 不依赖嵌入式终端。

## 待定决策

当前不创建 ADR，因为还没有代码和不可逆技术选择。

待定项记录在 `docs/engineering/01-decision-log.md`。当决策满足以下任一条件时升级到 `docs/adr/`：

- 影响持久化格式或迁移。
- 影响凭据、安全边界或隐私承诺。
- 影响跨模块接口。
- 影响分发渠道。
- 替换成本高。
