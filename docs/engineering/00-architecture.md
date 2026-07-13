# Capsule 工程架构

状态：Gate 0–8 Verified
最后更新：2026-07-13

## 当前仓库事实

- Swift 6 / SwiftPM，macOS 15+。
- `CapsuleApp`：纯 SwiftUI executable target。
- `CapsuleCore`：domain、metadata、Vault、SSH、probe。
- `CapsuleCoreTests`：unit 与受控 SSH integration tests。
- `scripts/`：build、test、Apple `container` integration fixture、secret scan、package、launch。
- 当前包含受确认、受边界约束的单 Host Remote Command、Command Snippets、单前台 Interactive SSH Terminal、typed Remote Docker/Compose read + mutation adapter，以及 typed LocalProcessRunner、AppleContainerAdapter/Coordinator、独立 AppleContainerVersionManager、Local Runtime resources/registry/history/diagnostics 与 Local Runtime UI。

## Gate 8 presentation architecture

- `Sources/CapsuleApp/DesignSystem/` 拥有 semantic color/typography/spacing/radius、Capsule-owned visible controls、state/failure/review/modal surfaces 与 appearance projection。
- `WorkspaceView` 只按 760/960/1180/1440 breakpoint 投影 Application Sidebar、Host Rail/Tabs、Local Runtime subnav、drawer 与 inspector；它不复制 Host、Remote Docker 或 Local Runtime snapshot。
- Application appearance/language 是 app-target preference，不修改 `MetadataDocument` schema；System mode 使用 SwiftUI dynamic color scheme，Terminal bridge只接收 theme payload，不重建 SSH session。
- `CapsuleModalScrim` 统一 overlay theme、safe-area、shadow、padding 与 stable identifier；具体 modal content、focus/default/cancel、immutable request 与 dispatch owner 仍属于各 feature。
- AppKit/WebKit 仍限于既有 window/terminal/handoff 边界；Gate 8 未新增依赖、万能 runner 或 persistence schema。

## 当前模块与数据流

```mermaid
flowchart LR
  UI["CapsuleApp / SwiftUI"] --> Model["AppModel"]
  Model --> Store["MetadataStore actor"]
  Model --> Vault["EncryptedCredentialVault actor"]
  Model --> Refresh["HostRefreshCoordinator"]
  Model --> Command["RemoteCommandCoordinator"]
  Model --> Terminal["SSHTerminalCoordinator"]
  Model --> Docker["RemoteDockerCoordinator"]
  Model --> LocalRuntime["AppleContainer coordinators / VersionManager"]
  Model --> LocalMetadata["Local Runtime History / Presets"]
  Refresh --> SSH["SSHProbeService"]
  Command --> CommandSSH["RemoteCommandService"]
  Terminal --> TerminalSSH["SSHTerminalService"]
  Docker --> DockerAdapter["RemoteDockerAdapter"]
  DockerAdapter --> DockerSSH["RemoteDockerService / bounded SSH exec"]
  LocalRuntime --> LocalAdapter["AppleContainerAdapter / typed argv"]
  LocalRuntime --> AppleMetadata["Apple official release metadata"]
  LocalRuntime --> Installer["System Installer visible handoff"]
  LocalAdapter --> LocalProcess["LocalProcessRunner"]
  LocalRuntime --> RegistryInput["Typed Registry Secret Input Runner"]
  Model --> Emulator["TerminalEmulatorAdapter / WKWebView"]
  SSH --> Trust["Known Host Verification"]
  SSH --> Probe["Fixed Linux Probe"]
  Probe --> Snapshot["HostSnapshot"]
  Store --> Metadata["metadata.json"]
  Vault --> VaultFile["credentials.vault"]
  Snapshot --> Store
  Model --> Audit["AuditRecord"]
  Audit --> Store
  LocalMetadata --> Store
```

### `CapsuleApp`

- `CapsuleApp.swift` owns scene and commands。
- `WorkspaceView` owns three-column shell and presentation routing。
- `AppModel` coordinates UI state and cross-store rollback；view 不直接持有 secret。
- `BackgroundRefreshScheduler` 只在 active scene + unlocked Vault 运行；`HostRefreshCoordinator` owns Host reservation、全局并发 8 和 cancellation lifecycle。
- UI 只消费 typed domain model，不解析 SSH raw output。
- Local Runtime UI 分别持有 discovery、resource inventory/detail、immutable action/update plan、dashboard 与 outcome 状态；不构造 argv、不乐观写 runtime state。
- Registry `SecureField` 在创建 async task 前复制到一次性 immutable secret 并同步清空；AppModel 不保存 secret string。

### `CapsuleCore`

- `Models.swift`：Host、CredentialReference、KnownHostRecord、HostSnapshot、AuditRecord、Settings。
- `MetadataStore`：versioned JSON document，copy-on-write + atomic rename。
- `EncryptedCredentialVault`：Argon2id + XChaCha20-Poly1305、独立文件、actor 隔离。
- `SSHProbeService`：NIOSSH channel lifecycle、authentication、trust、timeout/cancellation、固定 session command。
- `SnapshotFreshness`：以 `sampledAt`/`lastAttemptedAt`/`restoredAt` 投影 10 分钟 fresh/stale/Last-Known 状态；恢复与未来时间样本在新 probe 成功前保持 stale。
- `LocalBackupService`：metadata-only 与 encrypted Vault 两个独立 artifact 的 staged validation/atomic restore。
- `CommandSnippet` / `RemoteCommandRequestFactory`：typed variable validation、deterministic POSIX token rendering、risk/environment/confirmation 与 actual/redacted request pair。
- `RemoteCommandCoordinator`：current Host/Vault/Known Host revalidation、start/terminal redacted Audit、cancel-waits-for-Audit lifecycle。
- `RemoteCommandService`：共享 Gate 0 SSH connection runtime 的 bounded one-shot exec；stdout/stderr/status/duration 结构化返回。
- 共享 NIOSSH bounded-output handler 超限后停止累积并丢弃后续字节，等待 channel 正常终态再发布明确 failure；timeout/cancellation 负责不终止 producer 的主动清理，避免在 read callback 内关闭 child channel 与 receive-window bookkeeping 竞争。
- `SSHTerminalCoordinator`：immutable Host/credential revalidation、Trust/passphrase resume、privacy-safe start/terminal Audit 和 cancel-waits-for-Audit lifecycle。
- `SSHTerminalService`：独立、单会话、bounded SSH PTY byte stream；显式 PTY/shell reply、input、resize、watchdog、close/cancel 和 zero-resource outcome。
- `TerminalEmulatorAdapter`：承载离线 xterm.js 6.0.0 的 ephemeral locked-down WebKit boundary；checksum、message schema、parser acknowledgement、bounded scrollback、paste interception 和 navigation/network denial。
- `RemoteDockerAdapter`：typed read/mutation command rendering、Docker/Compose version detection、required flag probes、parser 与 capability mapping 的唯一 owner。
- `RemoteDockerCoordinator`：current Host/Vault/Known Host revalidation、runtime-only sampled/Last-Known state、immutable mutation plan/confirmation、state drift、post-action truth、Audit 与 cancel-waits-for-cleanup lifecycle。
- `LocalProcessRunner`：绝对 executable + argv、allowlisted environment、timeout/cancellation、stdout/stderr/combined bounds；拒绝 shell/launcher 及其 symlink。
- `AppleContainerAdapter` / `AppleContainerCoordinator`：固定 `/usr/local/bin/container` 的 read-only version/status/help/list JSON discovery，独立报告 host/binary/version/service/capability/running-resource truth。
- `AppleContainerResourceAdapter` / resource action coordinators：volume/network/container/image/registry typed read 与 mutation，绑定 exact identity、dependency、capability、sampled truth、impact、confirmation 与 five-outcome verification。
- `LocalRegistrySecretInputRunner`：只服务 registry login 的 typed one-shot stdin；普通 `LocalProcessRunner` 继续禁止 stdin，secret 不进入 argv/environment/result/error。
- `LocalRuntimeDashboard`：从当前 inventory 投影 CLI/service/capability、各资源域 availability/count/issue/sampled state，不持久化 runtime truth。
- `LocalRuntimeHistoryProjection` / `LocalRuntimeMetadata` / `LocalRuntimeDiagnostics`：把 action outcome 投影为 bounded redacted history、typed presets/preferences 与 privacy-safe atomic diagnostics export；Audit 仍为独立安全事件流。
- `AppleOfficialReleaseClient` / `AppleContainerVersionManager`：official stable signed metadata、immutable request/plan/confirmation、receipt/tool/host binding、两阶段 drift、private artifact/digest/signature、Installer handoff 与 bounded post-truth polling。
- `RemoteDockerService`：把 adapter 生成的 typed command 交给共享 SSH exec transport；read 与 mutation 各自使用 bounded output policy、timeout、dispatch-state mapping 和 tracked cleanup。

## 当前 SSH runtime 边界

- Citadel 0.12.1 负责 OpenSSH Ed25519 parsing 和 authentication delegate。
- NIOSSH 0.3.6 提供 SSH pipeline。
- Capsule 管理 TCP channel、SSH handler、session channel、Known Host、probe、timeout 和 cancellation。
- Probe output 上限 16 KiB，command 固定编译，禁止用户插值。
- Probe success requires explicit exit `0`; stderr、non-zero、missing exit status、parse、timeout 和 cancellation 分别失败；public return 后 tracked operation/transport/session 必须为零。
- 当前 `SSHProbeService` 不能直接扩展为任意命令或终端接口；新增执行面必须重新定义 protocol、lifecycle 和 output contract。

## 当前写入与持久化边界

- 默认目录：`~/Library/Application Support/Capsule`；override：`CAPSULE_DATA_DIR`。
- metadata：`metadata.json`；Vault：`credentials.vault`；Vault domain：`capsule-vault`。
- metadata format 2 新增 bounded `localRuntimeHistory`、typed `localRuntimePresets` 与 retention preferences；format 1 先完整 decode/validate 后迁移，失败保持旧磁盘与内存状态。
- metadata 与 Vault 的组合变更使用 candidate state + rollback，不能出现 Host 引用未保存 credential；目录/文件权限固定为 `0700`/`0600`。
- 默认 backup 只导出 metadata；encrypted Vault 需单独显式导出。metadata restore 校验 unlocked Vault 的磁盘/内存 envelope、UUID 和 credential kind；Vault restore 在 Argon2 前校验 KDF 范围，并校验当前 metadata UUID/kind，成功后返回 locked。
- 不探测身份切换前的目录、环境变量或 Vault domain，不提供 silent fallback。

## 执行架构

四类执行模式必须分离：

```mermaid
flowchart TB
  UI["Capsule UI"] --> RemoteCommand["RemoteCommandService"]
  UI --> Terminal["SSHTerminalSession"]
  UI --> RemoteDocker["RemoteDockerAdapter"]
  UI --> LocalRuntime["AppleContainerAdapter"]

  RemoteCommand --> SSHTransport["SSH Connection / Exec Channel"]
  Terminal --> SSHPTY["SSH PTY Channel"]
  RemoteDocker --> DockerCommand["Typed Docker / Compose Command"]
  DockerCommand --> SSHTransport
  LocalRuntime --> LocalCommand["Typed Apple container Command"]
  LocalCommand --> ProcessRunner["Local ProcessRunner"]

  SSHTransport --> RemoteHost["Selected Host"]
  SSHPTY --> RemoteHost
  ProcessRunner --> AppleCLI["Local Apple container CLI"]
```

### `RemoteCommandService`

- 只服务用户明确发起的一次性 Remote Command 或 Command Snippet。
- 输入包含 Host ID、渲染后 command、timeout、output policy、risk metadata 和 Audit context。
- 返回 stdout、stderr、exit status、duration、timeout/cancellation 分类。
- Command Preview 和发送内容必须来自同一个 immutable execution request。

### `SSHTerminalService`

- 使用独立 SSH PTY channel，不复用 exec command 的有限输出模型。
- 拥有 terminal size、单一 byte stream、parser acknowledgement backpressure、TCP keepalive/inactivity watchdog、disconnect 和 cleanup lifecycle。
- Credential、Known Host 和 transport 可以复用当前 SSH 基础设施；PTY state 不持久化为 command history。
- `AppModel` 只允许一个 foreground owner；Trust/passphrase retry 使用同一 request，Reconnect 创建新 request。

### `RemoteDockerAdapter`

- 绑定一个 Host，通过 `RemoteCommandService` 的受约束 transport 执行 adapter 生成的 typed Docker/Compose command。
- adapter 是 Docker/Compose version detection、argv rendering、parser 和 capability mapping 的唯一 owner。
- 不接受 UI 拼接的任意 Docker shell string，不默认使用 Docker TCP API。
- Docker resources 和 Compose projects 使用远端专属 domain model，必须携带 Host ID、sampledAt 和 capability version。
- 主刷新采集 discovery、images、all containers、one-shot stats 与 Compose project/container summaries；logs、ports、inspect、Compose config 是 typed on-demand read。
- mutation 分为 typed intent → fresh impact plan → bound confirmation → execution → CLI truth verification；adapter 之外不得存在 Docker mutation shell rendering。
- container/image/Compose identity 与计划绑定 Host ID、baseline `sampledAt` 和 capability version；发送前重新采样并比较 target、dependency、config 与最终 rendered command。
- 禁止 optimistic cache mutation。结果明确区分 not dispatched、verified、executed but unconfirmed 与 outcome unknown；cancellation 不代表 rollback。
- exec 只支持 non-interactive executable + argv；interactive PTY 仍属于独立 Terminal 边界。
- 当前最低验证 lane 是 Docker 24.0.9 + Compose 2.24.7，代表性新 lane 是 Docker 27.5.1 + Compose 2.32.4；版本与 required `--help` capability probe 必须同时满足。
- App presentation 使用 Host-bound typed selection 投影 Containers/Images/Compose
  resource table；小于 900px 的内容区使用 overlay inspector，其余使用 split
  inspector。两种布局只改变 presentation，不复制 snapshot、request 或 mutation truth。
- destructive review 与 outcome overlay 直接渲染 Core plan/outcome；背景 table/inspector
  同时停止 hit testing 并从 accessibility subtree 隐藏，避免在 modal 后仍可操作。

### `AppleContainerAdapter`

- 只管理本机 Apple `container` CLI，不经过 SSH。
- 本地 `ProcessRunner` 只接受 executable + argv + bounded environment，不接受 `/bin/sh -c` 拼接用户输入；registry login 的 stdin 由独立 typed one-shot runner 持有。
- adapter 是 Apple `container` version differences、capability 和 parsing 的唯一 owner。
- mutation 成功后重新查询 CLI truth；failure 不乐观写入假状态。
- volume/network create/delete/prune 绑定 exact dependency/eligible set；built-in/in-use/drift fail closed，Apple 1.0.0/1.1.0 不存在的 force flag 不得发明。
- registry login/logout 绑定 endpoint/account/credential metadata identity；Apple CLI Keychain 是 secret owner，Capsule 只保存非秘密 identity/outcome metadata。

### `AppleContainerVersionManager`

- 读取 installed version、官方 update metadata 和官方安装/更新机制。
- 生成 `RuntimeUpdatePlan`：current/target version、source、权限、service interruption、running resource impact、execution 和 post-update checks。
- 只接受 Apple GitHub stable signed package 与官方 SHA-256；下载到 private run directory，使用 `pkgutil --check-signature` 校验 Apple Containerization signer，再通过 `/usr/bin/open -a Installer.app` 交给可见系统授权 UI。
- 执行前两次重新验证 host/binary/receipt/tool/release/service/resource binding；Installer handoff 后轮询 CLI、receipt、service 与 safe smoke truth。
- 禁止 silent auto-update；只有用户确认后才能执行。更新完成后必须重新跑 version、service 和 CLI smoke checks。

## Runtime truth 与缓存

- Host Snapshot、Remote Runtime Snapshot 和 Local Runtime Snapshot 是不同 domain type。
- Docker/Compose 与 Apple `container` resource 不持久化为权威数据库；只允许保存 UI preference、redacted history 和明确标记的 cached snapshot。
- 每个 cached snapshot 必须包含 target、sampledAt、capability/version 和 stale/error state。
- post-action refresh 失败时保留旧 snapshot，但明确标记 mutation result 与当前 truth 未重新确认。

## 信任边界

| 边界 | 状态 | 主要风险 | Owner |
| --- | --- | --- | --- |
| Local metadata | Implemented | partial write、format mismatch | `MetadataStore` |
| Local Vault | Implemented | secret persistence、corruption | `EncryptedCredentialVault` |
| Remote SSH probe | Implemented | host impersonation、auth、unbounded I/O | `SSHProbeService` |
| Remote Command | Implemented | shell semantics、secret/output leak、wrong Host | `RemoteCommandCoordinator` / `RemoteCommandService` |
| Interactive SSH PTY | Verified | paste injection、session leak、unbounded stream、untrusted emulator output | `SSHTerminalCoordinator` / `SSHTerminalService` / `TerminalEmulatorAdapter` |
| Remote Docker/Compose read | Verified | wrong Host/resource、version drift、unbounded/partial output | `RemoteDockerCoordinator` / `RemoteDockerAdapter` / `RemoteDockerService` |
| Remote Docker/Compose mutation | Verified | destructive dependency、stale impact、wrong target、unknown remote outcome | `RemoteDockerCoordinator` / `RemoteDockerAdapter` / `RemoteDockerService` |
| Local process execution | Verified | argv injection、env leak、hung process | `LocalProcessRunner` |
| Apple runtime update | Verified | untrusted source、privilege、service interruption、partial update | `AppleContainerVersionManager` |
| Apple container resources/actions | Verified | arbitrary argv、dependency/resource drift、unbounded stream、unknown local outcome | `AppleContainerResourceCoordinator` / typed action coordinators |
| Registry credentials | Verified | secret in argv/history/logs、wrong endpoint/account deletion | `AppleContainerRegistryActionCoordinator` / `LocalRegistrySecretInputRunner` / Apple CLI Keychain |
| Local Runtime workflow metadata | Verified | runtime truth persistence、secret/raw-output leakage、migration partial write | `MetadataStore` / `LocalRuntimeHistoryProjection` / `LocalRuntimeDiagnostics` |
| Gate 8 presentation | Verified | hidden target/truth、inaccessible action、modal background leakage、theme/locale drift | `AppModel` projections / `DesignSystem` / feature Views |

## 测试分层

- Unit：Vault、metadata transaction、probe parsing、command rendering、redaction、terminal request/state/paste/bridge/emulator/AppModel lifecycle、version/capability parsing。
- Controlled SSH integration：三种 auth、trust、changed-key、timeout、cancellation、snapshot preservation。
- Remote Command integration：stdout/stderr/exit code、timeout/cancel、large output、Audit、`apt update` fixture。
- SSH PTY integration：password/protected-key passphrase、Trust resume、interactive input/output、resize、UTF-8/control、backpressure、watchdog、PTY rejection、disconnect、cleanup。
- Remote Docker/Compose integration：多版本 Linux fixtures、read + mutation CLI parity、impact/confirmation/drift、partial application、timeout/cancellation、large output、post-action refresh 与 cleanup。
- Local Apple `container` integration：Gate 5 discovery/version/update、Gate 6 system/container/image 与 Gate 7 volume/network/registry/dashboard/history/diagnostics 均已验证，包含 immutable plan、impact、drift、five outcomes、streaming、typed stdin、Audit/History separation。真实 Gate 7 验证使用 run-ID resources、authenticated loopback registry、独立临时 Keychain、完整前后 inventory/service/default/search-list capture；cleanup 后零残留且 full regression/release matrix 通过。
- App release：package、codesign、plist、launch with isolated data directory。
- Gate 8 presentation：breakpoint/state/theme/locale/source-policy unit、AX/keyboard identifiers、200% text、same-state prototype/native audit 与 packaged interaction。

## 依赖与变更规则

- 不为计划能力提前引入依赖或单一“万能 command runner”抽象。
- 新持久化格式、credential policy、remote arbitrary execution、PTY、local process execution 或 runtime update contract 必须写 decision log；不可逆且跨模块时升级 ADR。
- Remote Docker/Compose 开发前验证目标版本矩阵；Apple `container` 开发前重新验证官方 command、installation 和 update reference。
