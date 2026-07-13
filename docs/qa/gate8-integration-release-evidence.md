# Gate 8 Integration and Release Evidence

状态：`Verified`

日期：2026-07-13

范围：Precision Workbench 原生 SwiftUI 改造的跨 child 集成、Gate 0–7 回归、设计审计、发布产物与清理证明。

## 结论

Gate 8 的前七个 implementation child 与本 Integration & Release QA child 均已完成实现或审计验证。最终矩阵覆盖 semantic appearance、English/简体中文、760/960/1180/1440 响应式 shell、Host/Security、Commands/Terminal、Remote Docker/Compose、Local Runtime、Snippets/Audit/Settings、可访问性与发布门禁。最终设计审计无未解决 P0/P1/P2；四条执行边界、runtime truth、secret owner、immutable request、drift、timeout/cancellation 与 cleanup 合同未改变。

## Parent requirement matrix

| Requirement | Direct evidence | Result |
| --- | --- | --- |
| G8-R1 Unified visible design system | `DesignSystem/` semantic tokens与 shared surfaces；High Contrast、Reduced Motion、modal contract tests；7 个 child visual evidence | PASS |
| G8-R2 Unified interaction language | shared empty/failure/review/outcome surfaces；`CapsuleModalScrim` 收敛 9 个 overlay 入口；destructive review final recapture | PASS |
| G8-R3 Responsive native workspace | 760/960/1180/1440 projection tests；Host/Local Runtime drawer、Docker inspector、短窗与 200% text packaged captures | PASS |
| G8-R4 Copy and localization | String Catalog；English/简体中文 presentation tests；raw command/path/identity 保持原文 | PASS |
| G8-R5 Appearance | System/Light/Dark preference contract、dynamic SwiftUI color scheme、Terminal live theme update、High Contrast tests | PASS |
| G8-R6 Preserve verified behavior | Core 364 tests、App 105 tests、完整 SSH/Command/PTTY/Docker 双版本 integration、Apple runtime Gate 5–7 matrix | PASS |

## Final code adjustment

最终审计发现多个 modal flow 虽视觉一致，但 scrim 仍各自复制。新增 `CapsuleModalScrim` 统一 theme、opacity、safe-area coverage、shadow、padding 与稳定 identifier，并替换 Snippets、Audit、Settings、Terminal、Vault restore、Remote Docker mutation、Local Runtime action 和 runtime update 的重复实现。焦点、Escape、default/cancel 与各 flow owner 不变。

同时补充两类回归：

- High Contrast、Reduced Motion 与 shared modal source contract。
- Remote Docker executor 直接抛出 `CancellationError` 时映射为 `.operationCancelled`，mutation outcome 保持 `.outcomeUnknown`；生产映射已存在，本次增加直接回归证据。

## Automated checks

| Command | Result |
| --- | --- |
| `scripts/test.sh` | PASS；Core 364，36 skipped，0 failure；App 105，2 skipped，0 failure |
| presentation focused tests | PASS；Design System、Commands/Terminal、Docker、Local Runtime、Tools/Settings 共 40 tests |
| `scripts/build.sh --clean` | PASS；clean debug build |
| `scripts/secret-scan.sh` | PASS；source-policy scan 与 git-diff secret scan |
| `scripts/package-app.sh` | PASS；生成并签名 `build/Capsule.app` |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| `codesign --verify --deep --strict build/Capsule.app` | PASS；valid on disk / designated requirement satisfied |
| isolated `scripts/launch.sh --verify` | PASS；使用临时 `CAPSULE_DATA_DIR` |
| `git diff --check` | PASS |

## Controlled integration and runtime preservation

最终 `scripts/test-integration.sh` 完整矩阵通过：

- Password、key、protected-key、Known Host、probe、Remote Command、APT、Terminal PTY 与 resilience lanes。
- Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 的 discovery/read/App parity、container/image/Compose mutation、timeout、cancellation、large output、post-refresh、cleanup 与 secret isolation。
- 首次完整运行在 Docker 27 timeout lane 观察到一次 raw `CancellationError`；同 lane 隔离重跑通过。增加直接映射回归测试后，最终完整矩阵从头重跑并全部通过，因此不把首次现象隐藏或误写为产品成功。
- 测试前后真实 Apple runtime inventory 无差异；service 恢复为 `unregistered`，无 `capsule-*` 测试 container/image 残留。

Gate 5–7 本地 runtime 复核：

- `scripts/test-integration.sh --apple-runtime`：PASS，真实状态前后不变。
- `scripts/test-apple-runtime-ui.sh`：PASS，packaged Local Runtime parity。
- `scripts/test-gate6-local-runtime.sh`：PASS，受保护 inventory 不变，service 恢复。
- `scripts/test-gate7-local-resources.sh`：PASS，受保护 inventory、service、临时 Keychain default/search list 均恢复且零残留。

## Performance

`scripts/test-integration.sh --benchmark` 连续两次通过 20 Host、生产并发 8、round p95 ≤ 1500 ms 门槛：

- Run 1：round p95 1132.7415 ms；host p95 1084.462292 ms；200/200 success。
- Run 2：round p95 1126.092625 ms；host p95 1092.896458 ms；200/200 success。

## Design and accessibility audit

最终审计随 Integration & Release QA task 一并保存；task archive 后位于 `.trellis/tasks/archive/2026-07/07-12-gate8-integration-release-qa/research/design-audit.md`，精选截图位于同目录。六步结论：

1. Host overview：Healthy。
2. Remote Docker resource workbench：Healthy。
3. Local Runtime navigation/resources：Healthy。
4. Settings：Healthy。
5. 200% text scaling：Healthy。
6. Destructive review：Healthy after the shared-scrim fix。

证据还包括 AX tree、键盘/source-policy tests、High Contrast、Reduced Motion、stable identifiers 与同状态 prototype/native comparison。截图不能单独证明完整 VoiceOver rotor 或全量 WCAG 合规；System mode 未通过改变用户全局 macOS appearance 取证，其实时合同由无强制 override 的 dynamic color scheme、High Contrast resolution 和不重建 session 的 Terminal live update 共同证明。

最终结论：无未解决 P0、P1 或 P2。

## Child implementation commits

- `31a25c7` — Design Foundation。
- `112bfe8` — Responsive Shell。
- `0d43bcf` — Hosts & Security。
- `9c4897b` — Commands & Terminal。
- `91c57f2` — Remote Docker & Compose。
- `29c89f3` — Local Runtime。
- `31d8829` — Tools & Settings。
- Integration & Release QA 的 work commit 与 archive commit 见本文件所在 Git history；未 push。

## Preserved boundaries

- `RemoteCommandService` 继续只拥有 one-shot SSH exec。
- `SSHTerminalService` 继续只拥有 SSH PTY。
- `RemoteDockerAdapter` 继续拥有 typed remote Docker/Compose rendering、parsing 与 capability。
- `AppleContainerAdapter` / `LocalProcessRunner` 继续拥有 typed local Apple `container` execution。
- View 不持有 secret、不拼 shell command、不写 runtime truth；未新增依赖或 metadata schema。

## Residual risk

- 本证据验证本地签名 bundle，不包括 Apple notarization；notarization 仍是 1.0 条件。
- AX、keyboard 与 packaged interaction 覆盖关键路径，但不等同于第三方完整辅助功能认证。
- 受控 fixtures 覆盖已声明版本 lane；未来 Docker/Compose/Apple `container` command surface 变化仍需重新做 capability/parity 验证。

## Decision

Gate 8 Integration & Release QA：`Go / Verified`。
