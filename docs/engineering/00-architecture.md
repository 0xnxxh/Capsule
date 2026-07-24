# Capsule 工程架构

状态：Active
最后更新：2026-07-19
职责：描述当前模块、数据流、执行边界、状态真值和持久化合同。

## 构建与模块

Capsule 使用 Swift 6、macOS 15+ 和 SwiftPM：

- `CapsuleCore`：domain、persistence、security、SSH、Remote Docker 和 Local Runtime service/adapter/coordinator。
- `CapsuleApp`：SwiftUI application、`@MainActor AppModel` 动作 façade、focused `@Observable` presentation owner 和原生 workbench。
- `CapsuleAppleRuntimeFixture`：仅用于受控 Apple runtime integration。
- `CapsuleCoreTests` / `CapsuleAppTests`：核心和应用层验证。

主依赖为 Citadel、NIOSSH/NIO、Crypto 和 Sodium。Terminal emulator 使用随包校验的离线 xterm assets，不依赖网络 runtime。

## 总体数据流

```text
SwiftUI View
  → @MainActor AppModel
    → Coordinator / Service / Adapter
      → SSH transport 或 LocalProcessRunner
        → structured result / sampled truth
          → focused feature-state projection
            → View
```

View 只负责收集输入、显示 typed state 和发起 intent。它不得持有长期 secret、拼接 shell command、解析 raw runtime payload 或直接写持久化。

## 四类执行边界

| 边界 | Owner | 目的 | 禁止 |
|---|---|---|---|
| Remote Probe / one-shot command | `SSHProbeService`、`RemoteCommandService` | 固定只读 probe 与用户明确命令 | 与 PTY/Docker 合并为万能 SSH runner |
| Interactive SSH PTY | `SSHTerminalService`、`TerminalEmulatorAdapter` | 单前台交互 session | 持久化 transcript、复用 one-shot exec lifecycle |
| Remote Docker/Compose | `RemoteDockerAdapter`、`RemoteDockerMutationAdapter` | typed read/mutation over SSH | UI 拼命令、Docker TCP API、legacy fallback |
| Local Apple container | `AppleContainer*Adapter/Coordinator`、`LocalProcessRunner` | typed local read/mutation/update | shell launcher、任意 argv/stdin、silent privilege |

这些路径可以复用 trust、credential、transport 或通用 bounded-I/O primitive，但不能共享会扩大可执行面的公开接口。

## Host、Vault 与持久化

- `MetadataStore` 持久化 Host、Credential Reference、Known Host、Audit、Command Snippet 和允许的 workflow metadata。
- `CredentialVault` 单独保存 SSH secret；metadata 不包含 Vault payload。
- 默认数据根为 `~/Library/Application Support/Capsule`；测试和验证使用 `CAPSULE_DATA_DIR` 隔离。
- 写入采用 staged validation、copy-on-write/atomic replacement；失败保持磁盘与内存旧状态。
- 数据目录/文件保持 `0700`/`0600`。
- Backup 默认导出 metadata；encrypted Vault 使用独立显式 artifact。Restore 在替换前验证 schema、envelope、KDF、UUID 和 credential kind。

## SSH 生命周期

`SSHConnectionRuntime` 统一 Host/Credential/Known Host revalidation 和 transport cleanup。上层 coordinator 负责 intent-specific lifecycle：

- Probe 只运行固定命令并解析 bounded result。
- Remote Command request/preview/dispatch immutable；start Audit 必须先成功。
- Terminal 使用独立 PTY state machine、manual-read/backpressure、resize、watchdog 和 paste policy。
- Timeout/cancellation 先确定 winner，再关闭 owned channel/transport 并等待 cleanup；late result 不得覆盖公开 outcome。

## Remote Docker/Compose

`RemoteDockerCoordinator` 绑定 Host、credential、known-host、CLI/capability identity 和 sampled state。Adapter 拥有：

- version/capability discovery；
- command rendering；
- JSON/text parser；
- typed detail read；
- mutation request/impact rendering。

Read snapshot 为 runtime-only，并携带 `sampledAt`、version/capability 和 stale/error。Mutation 使用 plan → confirmation → drift check → dispatch → truth refresh；UI 不 optimistic 更新资源状态。

Remote Docker mutation 在 passphrase preflight 成功后才发布 preparing/executing。只有 immutable plan review 阻塞背景；准备、执行、结果和可恢复错误属于 feature-scoped presentation。

## Local Runtime

`LocalProcessRunner` 只接受 absolute executable URL、argv、allowlisted environment、bounded output 和 timeout，不提供 shell/stdin/PTY。`LocalStreamingProcessRunner` 为 typed long-running action 提供 acknowledgement backpressure、truncation、cancel 和 cleanup。

`StreamPresentationCoalescer` 是 App-only owner：以 75ms cadence 合并已由 Core 限界的 stream event，终态同步 flush，取消时丢弃 pending batch。它不改变 Core backpressure、字节计数、truncation 或 outcome。

Apple `container` 路径由多个 narrow owner 组成：

- Discovery/version：`AppleContainerAdapter`、`AppleContainerVersionManager`。
- System/container/image：对应 typed action adapter/coordinator。
- Volume/network/registry：resource/action coordinator。
- Registry login：专用 `LocalRegistrySecretInputRunner`，不是 generic stdin runner。
- Runtime-only truth：`AppleContainerLocalRuntimeTruthReader` 等 reader。
- Persistent non-secret workflow data：`LocalRuntimeMetadata`、History projection。

## 状态真值

| 数据 | 生命周期 | Owner |
|---|---|---|
| Host metadata / Known Host / Snippet / Audit | 持久化 | `MetadataStore` |
| SSH credential secret | 加密持久化 | `CredentialVault` |
| Host Snapshot | runtime + allowed Last-Known persistence | Host refresh/persistence contract |
| Remote Docker resources | runtime-only sampled state | `RemoteDockerCoordinator` |
| Local Runtime resources | runtime-only sampled state | Apple resource coordinators/readers |
| Local Runtime History/Diagnostics metadata | redacted persistent/exported projection | dedicated projection owners |
| Workspace/Host/Security/Command/Terminal/Docker/Local Runtime/Streaming presentation | process state | focused `@Observable` feature owners |
| UI selection、drawer、tab、local sheet draft | scene state | View |

任何 runtime resource cache 都不能成为第二套权威数据库。刷新时可保留上一份带原采样时间的 truth，完成后原子替换；失败转为携带当前 failure 的 Last-Known，刷新期间 mutation fail closed。

## UI 架构

`WorkspaceView` 组合 Application Sidebar、Host/Local Runtime context navigation 和 feature workbench。`AppModel` 保留动作 façade 与 service/coordinator 编排；独立 `@Observable` owner 持有 Workspace、Host、Security Prompt、Remote Command、Terminal、Remote Docker、Local Runtime 和 Streaming Presentation 状态。feature root 直接 `@Bindable` 对应 owner，兼容 forwarding property 不作为新的观察入口。View 只持有 layout、selection、drawer/tab 和本地 sheet draft。

`PerformanceDiagnostics` 默认关闭；`CAPSULE_PERF_DIAGNOSTICS=1` 时仅记录固定 surface/interaction 名，用于受控 20 次样本的 body count 与 p50/p95 对账，不接受动态用户或运行时内容。

AppKit/WebKit 只存在于已批准边界：

- `CapsuleApp.swift`：window/sheet configuration。
- `CapsuleApp.swift`：应用生命周期持有 `SPUStandardUpdaterController`；SwiftUI command 只调用窄化的 `CapsuleUpdateController.checkForUpdates()`，feed 与公钥由 bundle `Info.plist` 固定。
- `TerminalView.swift` / `TerminalSystemHandoff.swift`：Terminal bridge/handoff。
- `TerminalEmulatorAdapter.swift`：离线 WebKit terminal owner。

Release packaging 从 SwiftPM binary target 复制完整 `Sparkle.framework`（包括 Updater 与 XPC services）到 app bundle，注入版本后验证嵌套签名与隔离启动。`generate-appcast.sh` 仅使用本地 ignored private key 为版本化 DMG 生成固定 GitHub Release URL 的 appcast。

视觉、响应式与辅助功能合同由 [design system](../design/00-design-system.md) 负责。

## 变更原则

- 新执行面必须有独立 typed request、failure、timeout/cancel、cleanup 和 verification contract。
- 新持久化字段必须定义 migration/legacy decode、atomic write 和 backup/restore 行为。
- 新 mutation 必须绑定 target/baseline/confirmation/drift/post-truth。
- 跨模块且难以逆转的选择记录到 [decisions](01-decisions.md)。
