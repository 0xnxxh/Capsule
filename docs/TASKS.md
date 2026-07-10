# Capsule 任务追踪

最后更新：2026-07-10

## 当前任务：按目标能力纠偏正式文档

状态：Completed

- [x] 核对当前实现、验证证据和 `docs/capsule-docs/` 来源材料。
- [x] 识别产品偏差：SSH 操作链被后置、远端 Docker 缺少路线、Compose 被错误排除、Apple `container` 缺少版本更新管理。
- [x] 重写产品定位、需求与路线图，使六项用户目标都有明确状态和验收。
- [x] 同步 UI、架构、安全、QA、decision log 与术语。
- [x] 执行文档关键词、状态、链接和 diff 检查。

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

## 当前任务：Gate 1 Remote Command 与 Command Snippets

状态：Implemented / Verified / Awaiting User Confirmation
Trellis parent task：`.trellis/tasks/07-10-gate1-remote-command-snippets/`

- [x] Remote Command Core：immutable request、structured output、failure taxonomy、timeout/cancel/output bound、cleanup、真实 SSH/apt fixture。
- [x] Command Snippets：CRUD、typed/required variables、deterministic rendering、risk/environment/confirmation、redaction/Audit。
- [x] UI and Verification：Host 选择、preview、confirm、execute/cancel、structured result、完整发布验证与文档证据。
- [ ] 最终提交与 task archive 前报告范围、测试、真实证据和残余风险，等待用户确认。

## 后续 Backlog

### Gate 2：Interactive SSH Terminal

- [ ] SSH PTY session、terminal resize、disconnect 与 cleanup。
- [ ] Paste safety、large output/backpressure、keepalive。
- [ ] Capsule 内交互式终端 UI；Open in Terminal 作为辅助 handoff。

### Gate 3：Remote Docker Read Path

- [ ] 目标 Host Docker Engine 与 Compose capability discovery。
- [ ] Images、containers、logs、stats、ports、inspect。
- [ ] Compose projects、services、containers 与 config summary。
- [ ] CLI output parity、version fixtures、stale/error states。

### Gate 4：Remote Docker 与 Compose Mutations

- [ ] Container start/stop/restart/kill/remove/exec。
- [ ] Image pull/tag/remove/prune。
- [ ] Compose pull/up/down/start/stop/restart/logs。
- [ ] Host/resource/command/dependency impact confirmation 与 post-action refresh。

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

完成情况：Gate 0 已归档；Gate 1 代码、真实 SSH/APT、packaged UI E2E、release verification 与正式文档均已完成。

遗留问题：Gate 1 尚未提交或归档，等待用户确认；Gate 2–7 均未实现。Interactive Terminal、Remote Docker/Compose 和 Apple `container` 更新仍不能写成当前能力。

下一入口：用户复核范围、证据和残余风险后，才执行 git commit 与 Trellis archive。
