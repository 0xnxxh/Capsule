# Capsule 路线图

状态：Active
最后更新：2026-07-13

## 交付原则

- 先建立只读 truth 和能力检测，再开放 mutation。
- 每个 Gate 可独立演示、验证和回滚。
- 每个 mutation 必须有 command/action preview；destructive action 必须有 impact confirmation。
- 用户 Command、Remote Docker/Compose 和 Local Apple Container 使用不同 adapter，不共享未经约束的执行接口。
- 当前能力、已验证能力和计划能力严格分开。

## 已完成：MVP-0 Safe Host Visibility

状态：`Verified`

范围：SwiftUI app、Host CRUD、Encrypted Credential Vault、三种 SSH authentication、Known Host Verification、只读 Linux probe、Host Snapshot、Last-Known View、Audit、Settings、package/launch。

证据：`docs/qa/release-evidence-mvp0.md`。

Apple `container` CLI 当前仅用于创建受控 Linux SSH test fixture，不表示本地容器 GUI 或更新管理已经实现。

## Gate 0：SSH Foundation Hardening

状态：`Verified`
目标：为后续远端命令和容器操作加固连接与状态基座。

范围：20 Host 性能、background refresh、concurrency limit、stale policy、probe contract、备份恢复边界。

已实现：生产并发 8；active/unlocked immediate + 5-minute background refresh；10-minute stale projection；strict probe exit/output/error contract；separate metadata/encrypted-Vault recovery。

出口证据：`docs/qa/gate0-ssh-foundation-evidence.md`。

## Gate 1：Remote Command 与 Command Snippets

状态：`Verified`
目标：从选定 Host 安全执行一次性命令和可复用操作片段。

范围：command executor、stdout/stderr/exit status、timeout/cancellation、output bound、snippet variables、risk、environment restriction、preview、Audit。

出口：`apt update` 示例可在用户确认后发送到目标 Linux Host；preview 与发送内容一致；失败和取消可区分且不伪装成功。

已实现：单 Host immutable request、bounded stdout/stderr、non-zero/timeout/cancel/trust/auth/transport/output-limit 分类、Command Snippet CRUD/typed variables/risk/environment/confirmation、secret-safe Audit，以及 Host detail 的 preview/execute/cancel/result UI。

证据：`docs/qa/gate1-remote-command-evidence.md`。

## Gate 2：Interactive SSH Terminal

状态：`Verified`
目标：在 Capsule 内进入远端服务器进行交互式操控。

范围：PTY allocation、terminal emulation、resize、paste safety、keepalive、disconnect、session cleanup、Open in Terminal handoff。

已批准设计：单 Host/单前台 session、immutable request/state machine、bounded byte stream/scrollback、non-persistent transcript、allowlisted Audit；emulator 采用 Accepted `ADR 0002` 的离线 xterm.js 6.0.0 assets。

已实现：Host detail 入口、Trust/passphrase same-request resume、PTY input/output/resize、paste confirmation、Disconnect/explicit Reconnect、structured outcome、Open in Terminal boundary warning 和 shutdown cleanup。

出口：用户可建立、使用和明确关闭交互式 SSH session；断线、trust、credential 和 resize failure 有可复现证据。

## Gate 3：Remote Docker Read Path

状态：`Verified`
目标：通过 SSH 查看目标服务器的 Docker 与 Compose truth。

范围：Docker/Compose capability detection、image/container list、logs、stats、inspect、ports、Compose projects/services/containers、manual refresh、stale state。

出口：UI 可与同一 Host 同时间 CLI 输出对账；Docker 不存在、权限不足、daemon stopped、Compose 不可用和 parser failure 均明确显示。

已验证：Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 两条受控 Linux lane；真实 SSH discovery/read parity、typed detail reads、timeout/cancellation/large-output/cleanup、Host-bound packaged UI smoke 与完整发布门禁。证据：`docs/qa/gate3-remote-docker-read-evidence.md`。

## Gate 4：Remote Docker 与 Compose Mutations

状态：`Verified`
目标：在明确影响范围后操作远端容器资源和 Compose project。

范围：container start/stop/restart/kill/remove/exec；image pull/tag/remove/prune；Compose pull/up/down/start/stop/restart/logs。

出口：preview 与实际远端命令同源；每次操作绑定 Host；Compose `down`、prune、force remove 等动作展示 project、services、volumes 和不可逆影响；成功后重新查询远端 truth。

已验证：immutable typed request/impact/confirmation、执行前 Host/capability/resource/dependency drift revalidation、verified/executed-unconfirmed/outcome-unknown/not-dispatched 四态结果、non-interactive exec，以及两条 Docker/Compose lane 的全部 action CLI parity、partial application、timeout/cancellation/large-output/cleanup。证据：`docs/qa/gate4-remote-docker-mutation-evidence.md`。

## Gate 5：Apple container Discovery 与 Version Management

状态：`Verified`
目标：可信发现本机 Apple `container`，并让用户管理其安装和版本。

范围：macOS/architecture、binary、installed version、service、capability、official update metadata、install/update preview、user confirmation、post-update verification、diagnostics。

出口：missing/unsupported/outdated/current/service stopped 状态可区分；只使用经重新核对的官方来源；更新前展示版本变化、权限和运行中资源影响；更新后验证 version、service 和关键 CLI smoke path；禁止静默自动更新。

已验证：typed local process runner、AppleContainerAdapter、独立版本管理器、official signed metadata/digest/signature 门禁、immutable plan/confirmation、两阶段 drift、System Installer handoff、bounded post-truth polling、Local Runtime UI、隔离 fixture、packaged UI parity 与 Gate 0–4 full integration。完整回归经用户明确授权暂时启动/停止默认 service，最终 runtime 恢复原始 `unregistered` 状态。

## Gate 6：Local Apple Container Core

状态：`Verified`
目标：提供本地容器和镜像的日常 GUI 操作。

范围：system service status/start/stop；containers list/detail/logs/stats/inspect/run/start/stop/kill/delete；images list/pull/build/inspect/tag/push/delete/prune；typed plan/impact/confirmation、streaming、Audit 和 five-outcome truth。

边界：authenticated/unclassified registry workflow fail closed；不读取、导入或保存现有 registry secret。Command History 不属于 Gate 6。

出口：用户完成 discovery → controlled pull/build → run → logs/stats/inspect → lifecycle → delete；UI 与 CLI truth 可对账；full regression/release matrix 已通过。证据：`docs/qa/gate6-local-apple-container-core-evidence.md`。

## Gate 7：Local Resources 与 Polish

状态：`Verified`
目标：补齐 Apple `container` 资源面和 macOS 体验。

范围：volumes、networks、registries、dependency hints、Dashboard、redacted Local Runtime History、Diagnostics export、keyboard/menu commands、accessibility、Finder/Terminal integration、saved presets。

出口：in-use/builtin resource 在 dispatch 前阻断；registry secret 不进入 argv/environment/preview/Audit/History/logs/Diagnostics/metadata；受控真实 CLI、临时 Keychain 恢复、完整发布矩阵和 packaged UI parity 已通过。证据：`docs/qa/gate7-local-resources-macos-polish-evidence.md`。

## Gate 8：Precision Workbench UI/UX Redesign

状态：`Verified`

目标：在不改变 Gate 0–7 domain/security/runtime owner 的前提下，统一 Capsule 的视觉、交互、响应式、主题、本地化与辅助功能合同。

已验证：semantic System/Light/Dark/High Contrast、English/简体中文 String Catalog、760/960/1180/1440 adaptive shell、Host/Security、Commands/Terminal、Remote Docker/Compose、Local Runtime、Snippets/Audit/Settings、shared destructive review/modal、200% text、Reduced Motion 与 packaged UI comparison。完整 Core/App unit、controlled integration、benchmark、secret scan、package/plist/codesign/isolated launch 和 runtime cleanup 均通过；无未解决 P0/P1/P2。

证据：`docs/qa/gate8-integration-release-evidence.md`。

## 1.0 条件

- Signed and notarized app。
- Host、Command Snippet、SSH Terminal、Remote Docker/Compose 和 Local Apple Container 的发布范围均有明确状态。
- 纳入 1.0 的 mutation 全部有 preview；destructive action 全部有 impact confirmation。
- Remote Docker/Compose 与 Apple `container` 有版本/capability matrix 和 parity smoke test。
- Apple `container` 更新来源、权限、失败恢复和更新后验证合同完成。
- 没有已知 secret persistence、silent-success 或跨 Host 误操作 bug。

## 暂不进入 1.0

- Kubernetes、Docker Swarm、企业 RBAC、team accounts、cloud sync、policy engine。
- Extension system、内置 registry、AI autonomous operations。
- 无用户确认的批量远端 mutation 或静默自动更新。
