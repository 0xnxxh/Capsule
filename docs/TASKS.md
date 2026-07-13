# Capsule 任务追踪

最后更新：2026-07-13

## 当前任务：Gate 8 Precision Workbench UI/UX Redesign

状态：Completed / Verified / Archived
Trellis parent：`.trellis/tasks/archive/2026-07/07-12-gate8-precision-workbench-ui-ux/`
Integration child：`.trellis/tasks/archive/2026-07/07-12-gate8-integration-release-qa/`

- [x] 建立 Gate 8 parent 与 8 个有序 child tasks，并为每个任务写入 `prd.md`、`design.md`、`implement.md`。
- [x] 使用隔离 `CAPSULE_DATA_DIR` 启动当前原生应用，捕获 1220×760 empty workspace 与 Settings 基线；未连接真实 Host 或修改 runtime。
- [x] 在 1220×760 验证 prototype 的 Dark/English 与 Light/简体中文 Settings 即时切换，确认无 document-level overflow。
- [x] 完成原生与 prototype 同尺寸基线审计：当前原生仍为固定三栏、dark-only Boolean、无 locale/String Catalog、系统默认 visible controls；不能按 cosmetic-only restyle 处理。
- [x] Child 1 — Design Foundation：quality gate、focused/full unit、build、secret/package/sign/launch、原生 theme/locale/size/200% text proof 与 task archive 已完成。
- [x] Child 2 — Responsive Shell：adaptive shell、Host tabs、Local Runtime subnav、narrow drawers、keyboard/focus/AX、完整单测/build/secret/package/sign/isolated launch 与同尺寸 Design QA 已通过。
- [x] Child 3 — Hosts & Security：Host truth states、editor、Vault/trust/passphrase、restore/delete review、localized custom surfaces、security regressions、packaged UI 与同状态 Design QA 已通过。
- [x] Child 4 — Commands & Terminal：immutable command review/result、responsive composer、Terminal chrome/paste/handoff/failure、双语 failure taxonomy、受控 SSH/PTTY integration 与 packaged UI Design QA 已通过。
- [x] Child 5 — Remote Docker/Compose：响应式 typed resource tables/inspectors、能力与 Last-Known/error 状态、mutation impact/review/outcome、双版本 Docker/Compose integration、全量 release gate 与视觉证据已通过。
- [x] Child 6 — Local Runtime：九个 domain 的 typed workbench、filter/table/inspector、Last-Known/failure、mutation/update review、English/简体中文、controlled Apple runtime/package parity 与同状态 Design QA 已通过。
- [x] Child 7 — Tools & Settings：Snippet library/editor、Global/Host Audit、四区 Settings、真实 preference/backup/Vault/Audit owner、双语/响应式/packaged Design QA 与安全回归已通过。
- [x] Child 8 — Integration & Release QA：最终主题/语言/尺寸/状态/accessibility/release 矩阵、Gate 0–7 回归、runtime cleanup、无 P0/P1/P2 设计审计与权威文档收敛均已通过。

约束结果：未新增依赖、未修改 metadata schema、未执行真实生产远端 mutation；所有真实本地 runtime 验证使用受控 fixture 并恢复原状态。

## 已完成：Precision Workbench UI/UX Redesign Baseline

状态：Documentation completed / Archived
Trellis task：`.trellis/tasks/archive/2026-07/07-12-ui-ux-design-docs/`

- [x] 审计当前 docs、SwiftUI component usage、theme/i18n、响应式与可访问性风险。
- [x] 通过 Computer Use 验证当前应用主要页面和交互状态。
- [x] 选择 Precision Workbench 视觉方向并完成 Dark/Light、English/简体中文、760–1440px HTML/CSS 交互原型。
- [x] 使用独立 subagent 审计，并由第二个独立 subagent 复核；所有原型 P0/P1/P2 已关闭。
- [x] 将正式目标规范、可运行 prototype、精选证据与完整 Goal Prompt 写入 `docs/design/`。

## 已完成：Gate 3 Remote Docker Read Path

状态：Completed / Verified / Archived
Trellis parent task：`.trellis/tasks/archive/2026-07/07-11-gate3-remote-docker-read-path/`

- [x] 核验 `main` 基线 `4e40b95`、干净工作树与 Gate 0–2 archive；未重做 Gate 2。
- [x] 创建 Gate 3 parent task，并按 Core Adapter、Integration/Fixtures、UI/Verification 建立三个有序 child tasks。
- [x] 记录 Docker 24.0.9 / Compose 2.24.7 最低 lane 与 Docker 27.5.1 / Compose 2.32.4 代表性新 lane decision log；未新增依赖或 ADR。
- [x] 按 TDD 完成独立 `RemoteDockerAdapter`、Host-bound runtime state、typed on-demand read、failure taxonomy、Audit 与 cleanup。
- [x] 完成受控 Linux Docker/Compose fixtures、真实 SSH、多版本 CLI parity、timeout/cancel/large output 与 Gate 0–2 integration regression。
- [x] 完成 Host-bound SwiftUI、manual refresh、sampled/stale/error/Last-Known、资源与 typed detail 展示。
- [x] 完成 clean build、全量 unit/integration、secret scan、package、plist、codesign、launch 与最终 packaged UI smoke。
- [x] 完成 R7/roadmap/architecture/security/QA 与 `docs/qa/gate3-remote-docker-read-evidence.md`。
- [x] 用户已批准 Git staging、commit 与 Trellis archive；工作提交为 `4712b04`，未 push。

## 已完成基线：MVP-0 Safe Host Visibility

状态：Completed / Go
归档任务：`.trellis/tasks/archive/2026-07/07-10-capsule-mvp0/`

- Host CRUD、Vault、Credential Reference、Audit。
- Password、OpenSSH Ed25519、protected key authentication。
- Known Host first-use/reject/changed-key。
- Remote Probe、timeout/cancellation、Host Snapshot、Last-Known View。
- SwiftUI 三栏 UI、Settings、release packaging/launch。
- 原始证据：`docs/qa/release-evidence-mvp0.md`。

## 已完成：Capsule identity migration

状态：Completed / Go
Trellis task：`.trellis/tasks/archive/2026-07/07-10-capsule-project-migration/`

- Package、modules、types、paths、bundle、environment、Application Support 和 Vault domain 已切换为 Capsule。
- 真实 SSH integration fixture 已切换到 Apple `container` CLI orchestration。
- Clean build、unit、integration、secret scan、package、launch 和 residue scan 已记录为通过。
- 不读取或迁移旧产品数据、环境变量与 Vault。

## 已完成：Gate 0 SSH Foundation Hardening

状态：Completed / Verified / Archived
Trellis task：`.trellis/tasks/archive/2026-07/07-10-ssh-foundation-hardening/`

- [x] 20 Host benchmark 可重复运行；生产并发 8、round p95 ≤ 1500 ms、连续两次通过。
- [x] active-scene background refresh、明确并发上限、同 Host 去重、批量/单 Host/lifecycle cancellation。
- [x] 10 分钟 stale policy；stale/Last-Known/unavailable/never-refreshed 明确区分。
- [x] probe input/output/timeout/cancellation/error/cleanup 合同与测试。
- [x] metadata-only 默认备份与独立 encrypted Vault 备份恢复；无 secret 默认导出、无 silent fallback。
- [x] clean build、全量 unit、真实 SSH integration、secret scan、package、launch 最终门禁。

## 已完成：Gate 1 Remote Command 与 Command Snippets

状态：Completed / Verified / Archived
Trellis parent task：`.trellis/tasks/archive/2026-07/07-10-gate1-remote-command-snippets/`

- [x] Remote Command Core：immutable request、structured output、failure taxonomy、timeout/cancel/output bound、cleanup、真实 SSH/apt fixture。
- [x] Command Snippets：CRUD、typed/required variables、deterministic rendering、risk/environment/confirmation、redaction/Audit。
- [x] UI and Verification：Host 选择、preview、confirm、execute/cancel、structured result、完整发布验证与文档证据。
- [x] 最终提交与 task archive 前已报告范围、测试、真实证据和残余风险，并获得用户确认。

## 已完成：Gate 2 Interactive SSH Terminal

状态：Completed / Verified / Archived
Trellis parent task：`.trellis/tasks/archive/2026-07/07-10-gate2-interactive-ssh-terminal/`

- [x] SSH PTY session、terminal resize、disconnect 与 cleanup。
- [x] Paste safety、large output/backpressure、keepalive/watchdog。
- [x] Capsule 内交互式终端 UI；Open in Terminal 作为辅助 handoff。

## 当前任务：Gate 4 Remote Docker 与 Compose Mutations

状态：Completed / Verified / Archived
Trellis parent task：`.trellis/tasks/archive/2026-07/07-11-gate4-remote-docker-compose-mutations/`

- [x] Container start/stop/restart/kill/remove/non-interactive exec。
- [x] Image pull/tag/remove/prune。
- [x] Compose pull/up/down/start/stop/restart/logs。
- [x] Host/resource/capability/dependency immutable impact confirmation、drift revalidation、post-action refresh 与 unknown outcome。
- [x] Final clean build/full regression/package/codesign/launch、双版本 CLI parity 与 packaged UI evidence。
- [x] Requirements、roadmap、architecture、decision、安全、QA 与 Gate 4 evidence 一致标记 Verified。
- [x] 最终清理无 run-scoped Docker fixture、测试镜像或 Capsule app process。

四个 child tasks 与 parent task 已在用户批准后归档；工作提交为 `83c23f6`，未 push。

## 已完成：Gate 5 Apple container Discovery 与 Version Management

状态：Completed / Verified / Archived
Trellis parent task：`.trellis/tasks/archive/2026-07/07-12-gate5-apple-container-discovery-version-management/`

- [x] 核验 `main` 基线 `f5a69db`、干净工作树、Gate 0–4 archive/evidence 与现有用户改动；未重做已完成 Gate。
- [x] 建立 Gate 5 parent task 与四个有序 child tasks：Discovery/Local Process Runner、Official Metadata/Runtime Update Plan、Controlled Update Fixtures、UI/Verification。
- [x] 重新核对 Apple 官方 README、command reference、release metadata 与 update script；记录 Apple silicon/macOS 26、signed installer、1.1.0/digest 以及 unsigned fallback 风险。
- [x] 完成 typed Local ProcessRunner、AppleContainerAdapter 与 discovery contract。
- [x] 完成独立 AppleContainerVersionManager、official metadata、immutable RuntimeUpdatePlan、confirmation/request/environment/metadata/host binding 与两阶段 drift revalidation。
- [x] 完成隔离 update fixtures、安全 guard、CLI/service/smoke truth、cancel/partial/unknown outcome；不得修改开发机真实安装或默认 service 状态。
- [x] 完成 Local Runtime UI、AppModel/package parity、文档与 Gate 5 evidence。
- [x] 完成 clean build、完整 tests、只读 discovery、Gate 5 隔离 integration、secret scan、package、plist、codesign、launch 与 packaged UI smoke，并证明真实 runtime 前后不变。
- [x] 经用户明确授权覆盖 service mutation 约束后重跑 Gate 0–4 全量 integration；所有 SSH/Command/Terminal/Docker 24+27/Compose 2.24+2.32/read/mutation/outcome/cleanup/secret isolation lanes 通过，service 最终恢复为 `unregistered`。
- [x] 证据完整后标记 Gate 5 Verified；用户随后授权 commit 与 task archive，实现提交为 `d87f26f`，未 push。

## 后续 Backlog

### Gate 6：Local Apple Container Core

- [x] System service status/start/stop typed high-gate contract。
- [x] Container list/detail/logs/stats/inspect/run/start/stop/kill/delete。
- [x] Image list/pull/build/inspect/tag/push/delete/prune；registry auth fail closed。
- [x] Immutable plan/confirmation、drift binding、five outcomes、streaming/backpressure/cancel/cleanup、Audit。
- [x] AppModel/SwiftUI、packaged Gate 6 CLI parity、controlled real CLI fixture 与 source inventory preservation。
- [x] 完成 full build/tests/integration/benchmark/secret/package/plist/codesign/launch 矩阵并标记 Verified。

### Gate 7：Local Resources 与 Polish

- [x] Volumes、Networks、Registries 与 dependency/credential gates。
- [x] Dashboard、redacted Local Runtime History、Diagnostics export。
- [x] Keyboard/menu commands、accessibility、Finder/Terminal integration、saved presets。
- [x] Apple CLI 1.0.0/1.1.0/current-source matrix、metadata migration、controlled authenticated loopback、temporary Keychain restoration 与 zero-residue proof。
- [x] clean build、full tests/integration、Gate 5/6/7 lanes、benchmark、secret scan、package/plist/codesign、isolated launch 与 packaged UI parity。
- [x] 证据完整后标记 Gate 7 Verified；用户随后授权 commit 与 task archive，实现提交为 `475d738`，parent/children 已归档，未 push。

## Review

完成情况：Gate 0–8 已验证；Gate 8 work commit 与 child/parent archive 在本轮收尾，全部未 push。

遗留问题：所有 Gate 8 commits 均未 push；notarization 仍是 1.0 条件。

完成门：Gate 8 evidence、全部发布验证、八个 child 与 parent task archive 完成；未 push。
