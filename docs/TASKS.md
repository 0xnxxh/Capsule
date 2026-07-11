# Capsule 任务追踪

最后更新：2026-07-11

## 当前任务：Gate 3 Remote Docker Read Path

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

状态：Completed / Verified / Not Archived
Trellis parent task：`.trellis/tasks/07-11-gate4-remote-docker-compose-mutations/`

- [x] Container start/stop/restart/kill/remove/non-interactive exec。
- [x] Image pull/tag/remove/prune。
- [x] Compose pull/up/down/start/stop/restart/logs。
- [x] Host/resource/capability/dependency immutable impact confirmation、drift revalidation、post-action refresh 与 unknown outcome。
- [x] Final clean build/full regression/package/codesign/launch、双版本 CLI parity 与 packaged UI evidence。
- [x] Requirements、roadmap、architecture、decision、安全、QA 与 Gate 4 evidence 一致标记 Verified。
- [x] 最终清理无 run-scoped Docker fixture、测试镜像或 Capsule app process。

按用户要求未执行 `git add`、commit、task archive 或 push。

## 后续 Backlog

### Gate 5：Apple container Discovery 与 Version Management

- [ ] 官方支持矩阵、CLI distribution 和版本命令重新核对。
- [ ] Binary、macOS、architecture、service、installed version、capability detection。
- [ ] 缺失状态的安装引导或经确认的安装流程。
- [ ] 更新检查、目标版本、官方来源、权限和运行中资源影响预览。
- [ ] 用户确认更新、失败恢复、更新后 version/service/parity 验证。

### Gate 6：Local Apple Container Core

- [ ] Container list/detail/logs/stats/inspect。
- [ ] Run/start/stop/kill/delete 与 typed command preview。
- [ ] Image list/pull/build/tag/push/delete/prune。

### Gate 7：Local Resources 与 Polish

- [ ] Volumes、Networks、Registries 与 dependency/credential gates。
- [ ] Dashboard、Command History、Diagnostics export。
- [ ] Keyboard、menu bar、Finder/Terminal integration、saved presets。

## Review

完成情况：Gate 0–3 已验证并归档；Gate 4 typed mutation、双版本 destructive fixture、packaged UI parity 与完整 release gate 已验证。

遗留问题：Gate 5–7 未实现；Gate 4 Trellis tasks 尚未归档，等待用户明确批准。

完成门：Gate 4 evidence 已完整；未经用户明确批准不 stage、commit、archive 或 push。
