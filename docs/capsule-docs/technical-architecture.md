# 技术架构

## 架构目标

1. 所有 runtime 状态来自 Apple `container` CLI 或官方 API。
2. 命令执行可追踪、可取消、可复制、可测试。
3. 不把 GUI 状态伪装成 runtime 成功。
4. 适配 Apple `container` 版本变化。
5. 将危险操作的影响分析前置。

## 推荐技术路线

### App

- SwiftUI macOS app。
- Minimum target 需要跟随 Apple `container` 支持范围，默认 macOS 26。
- 使用 AppKit bridge 处理 embedded terminal、window toolbar 和 system integration。

### Runtime adapter

优先级:

1. 官方稳定 API，如果 Apple `container` 暴露适合 GUI 的 Swift API。
2. `container` CLI adapter。
3. 禁止私有目录解析作为主数据源。

MVP 默认采用 CLI adapter，因为它与用户心智和 command preview 完全一致。

## 模块划分

```text
App
  Shell
  Navigation
  Screens
  Components
Domain
  ContainerResource
  ImageResource
  VolumeResource
  NetworkResource
  RegistryResource
  SystemStatus
Runtime
  ContainerCLIAdapter
  CommandBuilder
  CommandRunner
  OutputParser
  CapabilityDetector
  OperationPlanner
Persistence
  SettingsStore
  CommandHistoryStore
  RecentItemsStore
Security
  KeychainStore
  Redaction
Diagnostics
  LogCollector
  DiagnosticsBundle
```

## CLI adapter

### 职责

- 检查 `container` binary path。
- 执行 read commands。
- 执行 mutation commands。
- 解析 stdout/stderr。
- 记录 command history。
- 把 exit code 映射为 typed error。
- 支持 streaming logs/build output。

### 非职责

- 不猜测 runtime 状态。
- 不吞 stderr。
- 不在 command failed 时更新 UI 为成功。
- 不在 parser 失败时返回空数组作为成功。

## 命令构建

所有 mutation flow 必须通过 `CommandBuilder` 生成命令。

```text
RunContainerIntent -> CommandPlan -> CommandPreview -> ExecutedCommand -> OperationResult
```

### CommandPlan 字段

- id
- action
- resource type
- resource identifiers
- argv array
- redacted display command
- raw command for execution
- environment additions
- working directory
- destructive impact
- requires confirmation
- timeout policy

### Redaction 规则

- registry password/token。
- env values matching secret/key/token/password patterns。
- build secrets。
- auth headers if future API adapter exists。

## 数据模型

### ContainerResource

```text
id: String
name: String?
status: running | stopped | exited | paused | unknown
image: String
createdAt: Date?
startedAt: Date?
ports: [PortMapping]
mounts: [Mount]
networks: [NetworkAttachment]
labels: [String: String]
resourceLimits: ResourceLimits?
rawInspect: JSON?
lastObservedAt: Date
```

### ImageResource

```text
id: String
repository: String
tag: String?
digest: String?
sizeBytes: Int64?
createdAt: Date?
inUseBy: [ContainerID]
rawInspect: JSON?
```

### VolumeResource

```text
name: String
mountpoint: String?
sizeBytes: Int64?
usedBy: [ContainerID]
createdAt: Date?
rawInspect: JSON?
```

### NetworkResource

```text
name: String
driver: String?
subnet: String?
gateway: String?
containers: [ContainerID]
rawInspect: JSON?
```

### SystemStatus

```text
serviceState: running | stopped | error | unknown
cliVersion: String?
macOSVersion: String
architecture: String
isSupportedHardware: Bool
capabilities: [Capability]
diskUsage: DiskUsage?
lastHealthCheck: Date
```

## Capability detection

启动时执行:

- `which container`
- `container --version` 或等价 version command。
- `container system status`
- `container system df` if available。
- `container help` / subcommand help sampling。

检测结果用于:

- 禁用不可用 action。
- 在 tooltip 中说明原因。
- 选择 parser strategy。
- 生成 diagnostics。

## 刷新策略

### Read refresh

- App foreground: 5s 到 10s refresh running containers stats。
- Resource lists: manual refresh plus after mutation。
- Logs: only active selected container streaming。
- Build output: operation scoped stream。

### Stale state

如果 refresh 失败:

- 保留旧数据但标记 stale。
- 显示 last successful refresh time。
- 不允许基于 stale data 执行 destructive action，除非重新确认并重新拉取影响对象。

## Operation lifecycle

```mermaid
flowchart TD
  A[User action] --> B[Build intent]
  B --> C[Detect capability]
  C --> D[Plan command]
  D --> E[Preview impact]
  E --> F{Needs confirmation}
  F -->|Yes| G[Confirm]
  F -->|No| H[Execute]
  G --> H
  H --> I[Stream output]
  I --> J[Parse result]
  J --> K[Refresh affected resources]
  K --> L[Show result]
  H --> M[Failure]
  M --> N[Show stderr and diagnostics]
```

## Dangerous operations

### Destructive action list

- Delete container。
- Delete image。
- Delete volume。
- Delete network。
- Prune images/volumes/networks/containers。
- Kill container。
- Stop system service。
- Logout registry。

### Impact analysis

Before confirmation:

- Resolve selected IDs to current resource names。
- Re-fetch inspect/list result。
- Check running/in-use relationships。
- Estimate space recovery when available。
- Generate blocked/warning/destructive severity。

## Security

### Credentials

- Registry credentials stored in Keychain where GUI owns credential input。
- If CLI manages credentials itself, GUI does not duplicate secret storage。
- Never write secret values to command history。

### File access

- Host path mounts selected through NSOpenPanel。
- Persist bookmarks only when user saves a preset。
- Copy in/out requires explicit source and destination confirmation。

### Command execution

- Use argv array, not shell string interpolation。
- No unescaped user input through shell。
- Working directory explicit for build context。

## Error model

### RuntimeError

```text
binaryNotFound
unsupportedSystem
serviceStopped
capabilityUnavailable
commandFailed(exitCode, stderr, stdout)
parseFailed(command, stdout)
permissionDenied
operationCancelled
timeout
unknown
```

### UI requirement

Every error view includes:

- Summary。
- Command redacted。
- Exit code。
- stderr。
- stdout when useful。
- Copy diagnostics。
- Retry if safe。

## Persistence

### Store locally

- App settings。
- Recent images。
- Recent run configurations。
- Command history redacted。
- Window/sidebar/table preferences。

### Do not persist by default

- Raw logs。
- Full inspect JSON snapshots。
- Registry secrets。
- Env secret values。

## Testing strategy

### Unit tests

- CommandBuilder for every supported action。
- Redaction。
- OutputParser fixtures。
- CapabilityDetector fixtures。
- Impact analysis。

### Integration tests

- CLI adapter with fake `container` binary fixtures。
- Streaming output handling。
- Timeout/cancel behavior。

### Manual smoke tests

- Fresh install, service stopped。
- Service start。
- Pull nginx。
- Run nginx with port mapping。
- View logs。
- Exec shell。
- Stop/delete container。
- Build sample Dockerfile。
- Delete/prune resources。

### Visual QA

- Empty project state。
- Many containers state。
- Long image names。
- Long logs。
- Error states。
- Narrow window。
- Light and dark mode。

## Implementation sequencing

1. CLI adapter and typed domain models。
2. System health and capability detection。
3. Containers list/detail/logs/actions。
4. Run Container sheet with command preview。
5. Images pull/build/delete。
6. Volumes and networks。
7. Registries and command history。
8. Diagnostics export。

## Open questions

- Apple `container` 是否提供稳定 JSON 输出格式，还是需要组合 inspect/list 解析。
- `container stats` 当前输出是否适合持续采样。
- `container logs` 是否支持 follow/timestamps/tail flags。
- Registry credentials 由 CLI 还是 GUI 接管更安全。
- Embedded terminal 使用系统 Terminal handoff 还是内嵌 PTY。
