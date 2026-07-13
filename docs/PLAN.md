# Capsule 总体方案

状态：Active  
最后更新：2026-07-13

## 目标

把 Capsule 发展为 macOS 原生、本地优先、可解释的服务器与容器管理工作台，覆盖三条产品能力线：

1. 远端服务器：添加 SSH Server、快速查看状态、执行 Command Snippet、进入交互式 SSH Terminal。
2. 远端容器：通过现有 SSH 连接查看和管理 Docker images、containers 与 Compose projects。
3. 本地容器：作为 Apple `container` 的原生 GUI，覆盖资源操作、system 状态以及安装与版本更新。

当前只把已有代码和验证证据标记为 `Verified`；其余能力均为 `Planned`，不能因进入路线图而写成已经可用。

## 当前已完成

- SwiftUI Precision Workbench adaptive app shell。
- Host CRUD、Capsule Encrypted Credential Vault。
- 三种 SSH authentication、Known Host Verification。
- 固定只读 Linux Remote Probe、Host Snapshot、Last-Known View。
- Gate 0 SSH Foundation Hardening：20 Host benchmark、并发 8 的 active-scene background refresh、10 分钟 stale policy、probe 合同、metadata/Vault 分离备份恢复。
- Gate 1 Remote Command 与 Command Snippets：immutable preview/execution request、bounded one-shot SSH exec、typed Snippet CRUD、risk/environment confirmation、redacted Audit、最小 UI 闭环。
- Gate 2 Interactive SSH Terminal：immutable PTY request/state machine、bounded byte stream、离线 xterm.js adapter、paste safety、单前台 SwiftUI loop 和 privacy-safe Audit；实现与 release gate 已通过。
- Gate 3 Remote Docker Read Path：独立 typed adapter、Docker/Compose discovery、images/containers/stats、typed logs/ports/inspect/config、runtime-only stale/Last-Known state、Host-bound UI 与受控多版本 CLI parity；实现与 release gate 已通过。
- Gate 4 Remote Docker 与 Compose Mutations：typed container/image/Compose actions、immutable impact/confirmation、执行前 drift revalidation、post-action CLI truth 与 explicit unknown outcome；双版本 destructive fixture、packaged UI parity 与完整 release gate 已通过。
- Audit、Settings、build/test/integration/package/launch 证据。
- Capsule package、bundle、runtime data 与文档身份迁移。

## 当前文档纠偏

- 将 Command Snippets、SSH Terminal 和远端 Docker/Compose 恢复为核心产品能力，而不是附属 backlog。
- 将远端 Docker 明确定义为通过 SSH 调用目标服务器的 Docker CLI，不依赖 Docker TCP API。
- 将 Compose Project 管理移出“非目标”，纳入远端 Docker 路线。
- 将 Apple `container` 定义为并列的本地运行时工作台，而不是覆盖远端服务器主线的单一产品方向。
- 补充 Apple `container` 安装状态、已安装版本、更新检查、用户确认更新和更新影响验证。

## 交付顺序

### Gate 8：Precision Workbench UI/UX Redesign

- 状态：`Verified / Archived`；八个有序 child 与 parent 均已完成独立 quality gate、reviewable commit 与 Trellis archive，未 push。
- 建立 semantic Dark/Light/System token、应用内 English/简体中文、统一自定义 visible components、统一状态/错误/复核交互和响应式窗口 shell。
- 分阶段覆盖 Hosts/Security、Commands/Terminal、Remote Docker/Compose、Local Runtime、Snippets/Audit/Settings，再执行完整集成与发布 QA。
- 保留 Gate 0–7 已验证的 domain、security、runtime truth、immutable request、drift、Audit/redaction、timeout/cancel/cleanup 与执行边界。
- 任务顺序：Design Foundation → Responsive Shell → Hosts & Security → Commands & Terminal → Remote Docker/Compose → Local Runtime → Tools & Settings → Integration & Release QA；每个 child 独立验证、提交和归档后再进入下一个。
- Design Foundation 不修改 `MetadataDocument` schema：Appearance/Language 使用 app-target 偏好边界；semantic tokens、String Catalog、共享 visible primitives、Settings proof 与 live Terminal theme contract 已通过 child quality gate并归档。
- Responsive Shell 已实现 760/960/1180/1440 adaptive Application Sidebar、Host Rail、Host Header/Tabs、Local Runtime subnav、narrow drawer、focus/keyboard/VoiceOver 基础；未改写 AppModel runtime truth、执行路径或 metadata schema。
- Local Runtime 已实现 Dashboard 与五类资源的同构 typed workbench、System/History/Diagnostics、current/Last-Known/partial/failure presentation、typed mutation/update review 与 five outcomes；未改变 ProcessRunner、registry secret、runtime-only truth 或 metadata schema 边界。
- Hosts & Security 已将 Host Overview/editor、Vault、Known Host、passphrase、Host deletion 与 backup/restore review 迁移到 shared Capsule surfaces；fresh/stale/Last-Known/offline/never/loading/filter-empty 明确区分，typed error/secret/trust/Audit/atomic persistence owner 保持不变。
- Commands & Terminal 已将 command composer/immutable review/structured result 与 Terminal chrome/paste/handoff/outcome 迁移到 shared surfaces；one-shot exec 与 PTY 仍严格分离，同一 request resume、live resize/new-request reconnect、bounded output/backpressure/privacy 与 cleanup 合同均通过受控 SSH 和 packaged UI 验证。
- Remote Docker/Compose 已实现响应式 Containers/Images/Compose typed tables、键盘选择、split/overlay inspector、typed reads、能力/版本/sample/Last-Known/error 状态和 destructive review/outcome；Host/capability/baseline binding、adapter command owner、drift、post-action CLI truth、Audit/redaction 与无 optimistic mutation 合同保持不变，并通过 Docker 24/27 + Compose 2.24/2.32 受控矩阵。
- Tools & Settings 已将 Command Snippets library/editor、Global/Host Audit 与 General/Security/Local Data/Terminal Settings 迁移到 shared surfaces；appearance/language、probe timeout、Vault lock/manage、metadata backup/restore 与 Audit clear 均绑定真实 owner，固定 refresh/Terminal 合同明确只读展示，未模拟不存在的偏好或修改 metadata schema。
- Integration & Release QA 已通过 Core 364/App 105 unit、完整 SSH/Command/PTTY/Docker 双版本 integration、Apple runtime Gate 5–7 controlled matrix、连续两次 benchmark、secret scan、clean build、package/plist/codesign/isolated launch、runtime cleanup 与最终设计审计；无未解决 P0/P1/P2。
- 详细目标与验收：`docs/design/00-design-system.md`；完整新 Session Prompt：`docs/design/CODEX-UI-UX-REDESIGN-GOAL.md`。

以下 Gate 0–8 为当前已验证产品基线。

### Gate 0：现有 SSH 基座加固

- 状态：Verified；clean build、全量测试、真实 SSH、secret scan、package、launch 结果记录于 `docs/qa/gate0-ssh-foundation-evidence.md`。
- 20 Host 性能阈值：生产并发 8，受控基准单轮 p95 ≤ 1500 ms，连续两次通过。
- active scene + unlocked Vault 才刷新；立即执行一轮，之后每 5 分钟，无重叠，inactive/lock/delete/restore/shutdown 取消并等待 cleanup。
- stale window 为 10 分钟；stale/Last-Known 不显示为实时指标。
- metadata backup 默认不含 secret；encrypted Vault 是独立显式 artifact，恢复 fail-closed 且原子。
- 该 Gate 是后续远端操作的质量门，不实现 Remote Command、Terminal、Docker/Compose 或 Apple `container` GUI。

### Gate 1：Remote Command 与 Command Snippets

- 状态：Verified / Archived；Trellis parent task 已归档至 `.trellis/tasks/archive/2026-07/07-10-gate1-remote-command-snippets/`，三个 child tasks 位于同一 archive 目录。
- 单 Host 命令执行、结构化 stdout/stderr/exit status、timeout、cancellation。
- 可复用 Command Snippet、变量校验、风险级别、环境限制、命令预览与 Audit。
- `apt update` 等用户明确发起的命令属于本 Gate；禁止隐藏执行或把失败包装成成功。
- 按 Remote Command Core、Command Snippets、UI/Verification 三个顺序子任务交付；最终提交与归档需用户确认，已于 2026-07-10 获得确认。
- 验证证据记录于 `docs/qa/gate1-remote-command-evidence.md`。

### Gate 2：Interactive SSH Terminal

- 状态：Verified / Archived；Trellis parent task 归档于 `.trellis/tasks/archive/2026-07/07-10-gate2-interactive-ssh-terminal/`，terminal emulation dependency 已获批准并记录于 Accepted `ADR 0002`。
- 在 Capsule 内建立可交互 SSH PTY session，支持 resize、disconnect、reconnect 边界和 paste safety。
- PTY transport 复用现有 NIOSSH/Citadel runtime；terminal emulator 必须采用成熟实现，禁止自研残缺 ANSI parser。
- single Host、single foreground session；bounded stream/scrollback、keepalive、explicit cancellation/cleanup、non-persistent transcript 和 allowlisted Audit 是发布门禁。
- Open in Terminal 可作为辅助入口，但不能替代本 Gate 的完成标准。

### Gate 3：Remote Docker Read Path

- 状态：Verified / Archived；Trellis parent 已归档至 `.trellis/tasks/archive/2026-07/07-11-gate3-remote-docker-read-path/`，三个有序 child tasks 位于同一 archive 月目录。
- 通过已验证 SSH transport 发现 Docker binary、daemon access、Engine/API、Compose version 与 required output capabilities。
- 查看 images、running/stopped containers、one-shot stats，并通过 typed on-demand read 查看 logs、inspect、ports 与 Compose config summary。
- Compose projects、services 与 containers 使用远端专属 Host-bound domain model；所有 sampled result/resource 携带 `sampledAt` 与 capability schema/version。
- runtime snapshot 只保存在内存；失败保留 Last-Known 并显式标记 stale/error，不维护第二套权威资源数据库。
- Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 受控 Linux fixtures、同 Host CLI parity、packaged UI smoke 和完整 release gate 证据记录于 `docs/qa/gate3-remote-docker-read-evidence.md`。

### Gate 4：Remote Docker 与 Compose Mutations

- 状态：Verified / Archived；Trellis parent 与四个有序 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`。
- Container start/stop/restart/kill/remove/exec。
- Image pull/tag/remove/prune。
- Compose pull/up/down/start/stop/restart/logs 与 project impact preview。
- preview/confirmation/实际命令绑定同一 immutable typed plan；UI 不接触 shell string。
- destructive review 展示 Host、对象/ID/状态、affected count、dependencies、force/volume/recreate、不可逆与恢复方式；成功后重新读取 CLI truth。
- cancellation 不声明 rollback；无法确认远端结果时显示 outcome unknown，并尝试安全 refresh。
- Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 的完整证据记录于 `docs/qa/gate4-remote-docker-mutation-evidence.md`。

### Gate 5：Apple container Discovery 与 Version Management

- 状态：Verified / Archived；Trellis parent 与四个 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`，实现提交为 `d87f26f`。
- 检测 macOS、Apple silicon、CLI、system service、installed version 和 capability。
- 支持缺失状态引导、官方来源更新检查、目标版本展示和用户确认的安装/更新流程。
- 更新前展示下载来源、权限、service/container 影响和不可用能力；更新后重新验证 version、service 与 CLI parity。
- Apple 当前官方支持 Apple silicon + macOS 26，并通过 Apple GitHub Releases 分发 signed installer；Capsule 只接受 signed asset、官方 SHA-256 digest 与有效 package signature，不执行官方脚本的 unsigned fallback。
- 不静默自动更新；Gate 5 不提供 downgrade/rollback，Installer handoff 后必须以 CLI/receipt/service/smoke truth 区分 verified、partial、unconfirmed 与 unknown outcome。
- Gate 5 unit、只读 discovery parity、隔离 update integration、packaged UI parity 与 Gate 0–4 full integration 均通过。完整回归在用户明确授权覆盖约束后暂时启动/停止默认 `com.apple.container.apiserver`；结束后 version/commit、receipt、binary identity、service JSON/exit code 与前置快照一致，service 恢复为 `unregistered`。

### Gate 6：Local Apple Container Core

- 状态：Verified / Archived；parent 与四个 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`，实现提交为 `9c7bd8e`，未 push。
- System service status/start/stop；start 固定 `--disable-kernel-install` 并要求本地 vminit/kernel readiness。
- Containers list/detail/logs/stats/inspect/run/start/stop/kill/delete。
- Images list/pull/build/inspect/tag/push/delete/prune；authenticated/unclassified registry workflow 在 Gate 7 credential contract 前 fail closed。
- immutable typed request/impact/confirmation、preview/execution 同源、执行前 CLI/service/capability/resource/dependency/config drift revalidation、执行后 CLI truth refresh。
- bounded streaming/backpressure、timeout/cancellation/exactly-once cleanup；结果区分 notDispatched、verified、executedUnconfirmed、partialApplication、outcomeUnknown。
- 证据：`docs/qa/gate6-local-apple-container-core-evidence.md`；clean build、full tests/integration、benchmark、secret scan、package/plist/codesign、isolated launch 与 packaged UI parity 全部通过。

### Gate 7：Local Resources 与 Polish

- 状态：Verified / Archived；实现提交为 `475d738`，Gate 7 parent 与五个 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`，未 push。
- Volumes/Networks list/detail/inspect/create/delete/prune，绑定 dependency、affected count、built-in/in-use、data-loss、exact prune set 与 drift。
- Registry list/login/logout、Apple CLI Keychain 单一 secret owner、typed one-shot stdin；authenticated push/pull 只在 run-ID loopback fixture 中验证。
- Dashboard、bounded redacted Local Runtime History、typed presets、metadata v1→v2 staged migration 与 privacy-safe Diagnostics export。
- keyboard/menu commands、accessibility、Finder/Terminal handoff 与 packaged UI CLI parity。
- 证据：`docs/qa/gate7-local-resources-macos-polish-evidence.md`；clean build、full tests、Gate 5/6/7 integrations、full integration、benchmark、secret scan、package/plist/codesign、isolated launch 与 packaged UI smoke 全部通过。

## 关键边界

- Remote Docker/Compose 复用 Host、SSH trust 和 SSH credential，但拥有独立 adapter 与资源模型。
- Local Apple Container 使用本地 process runner；不得复用远端 SSH execution 实现。
- 用户 Command Snippet、typed Docker command 和交互式 Terminal 是三种不同执行模式，不能用一个未经约束的字符串接口混用。
- Runtime truth 不复制为第二套资源数据库；缓存必须显示 sampled/stale time。
- Preview 与 execution 同源；destructive action 必须有 impact confirmation。
- Apple `container` 版本更新必须用户发起、来源可验证、失败显式，并在执行前说明权限与运行中资源影响。

## 风险与回滚

- Gate 1 shell command 使用目标账户的 shell semantics；它不是 shell sandbox。交互式 Terminal 仍需独立 PTY/backpressure/paste 合同。
- Docker/Compose command surface 随远端版本变化；capability detection 必须基于目标 Host，不可假定版本一致。
- Apple `container` command surface 和分发方式会变化；每个 Gate 开始前重新核对官方资料与本机 CLI。
- 每个 Gate 独立验证；失败不能通过 silent fallback、mock success 或隐藏 stderr 掩盖。

## 总体验证

- 当前基座：build、unit、controlled SSH integration、secret scan、package、launch。
- Remote Command：preview/执行一致、exit status、timeout、cancellation、redaction、Audit。
- SSH Terminal：PTY lifecycle、resize、paste、disconnect、credential/trust failure。
- Remote Docker/Compose：Gate 3 read 与 Gate 4 mutation 的双版本 fixture、CLI parity、impact、drift、post-action refresh 和 unknown outcome 已验证。
- Apple `container`：discovery、version/update fixture、CLI parity、service/resource smoke path。
- 文档：六项用户目标与 Gate 8 UI/UX 均有需求、路线、架构、安全和 QA 映射，且 Gate 0–8 状态标签一致。
