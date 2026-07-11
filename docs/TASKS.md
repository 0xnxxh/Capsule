# Capsule 任务追踪

最后更新：2026-07-11

## 当前任务：Gate 2 Interactive SSH Terminal

状态：Completed / Verified / Archived

- [x] 核验基线 `88555fe`、干净工作树与 Gate 1 parent/child archive。
- [x] 修正 `docs/PLAN.md` 的 Gate 1 状态和实际 archive 路径。
- [x] 创建 Gate 2 parent task 与 SSH PTY Core/Lifecycle、Terminal Emulation/Input Safety、UI/Integration/Verification 三个 child tasks。
- [x] 比较 terminal emulation 候选的维护、许可证、macOS/Swift 兼容、体积和安全边界。
- [x] 用户批准离线 xterm.js dependency；`ADR 0002` 已转为 Accepted，planning review 完成。
- [x] 完成 SSH PTY Core/Lifecycle child task；保持未归档以遵守最终用户门禁。
- [x] 按 TDD 完成 PTY core、terminal safety、UI/integration 与受控 loopback OpenSSH 验证。
- [x] 完成 build、全量 unit、integration、secret scan、package、codesign、launch 和最终证据报告。
- [x] 用户已确认执行 git add、单个 Gate 2 commit 与 Trellis archive；不得自行 push。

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

## 后续 Backlog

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

完成情况：Gate 0、Gate 1 与 Gate 2 均已验证并归档；Gate 2 实现、clean build、全量回归、真实 SSH、packaged UI、package/codesign/launch 与证据复核均已完成。

遗留问题：Gate 3–7 未实现。Remote Docker/Compose 和 Apple `container` 更新仍不能写成当前能力。

完成门：Gate 2 实现与验证全部通过；最终范围/证据/风险报告已确认，单个 feature commit 与 task archive 已获授权；未 push。
