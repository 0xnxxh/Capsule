# Gate 5 Apple container Discovery and Version Management Evidence

版本：Gate 5 typed discovery + signed version management
日期：2026-07-12
基线：`main` `f5a69db`
决策：Go / Verified

实现期间用户/外部流程在同一工作树提交了 `1a317c6`（`AGENTS.md`）与 `a7be905`（Graphify output / `.gitignore`）；Gate 5 未改写、删除或暂存这些变更。最终验证运行于当前 `main` `a7be905` 之上，两个提交均未修改 Gate 5 product/test/script files。

## 实现范围

- typed `LocalProcessRunner`：绝对路径、argv、allowlisted environment、timeout、cancellation、独立/combined output bounds 与 cleanup；拒绝 shell、launcher、direct installer 及 symlink 绕过。
- read-only `AppleContainerAdapter` + `AppleContainerCoordinator`：host support、binary identity、CLI version/build/commit、service、required JSON capabilities、running container count 与 sampled issues 独立建模。
- 独立高门禁 `AppleContainerVersionManager`：official metadata、immutable request/plan/confirmation、host/binary/receipt/tool/source binding、expiry、执行前两次 drift revalidation。
- official signed package：精确 Apple GitHub API/tag/download URL、stable release、signed filename、bounded size、SHA-256、private `0700/0600` artifact、typed `pkgutil --check-signature`。
- 更新执行：只通过 `/usr/bin/open -a Installer.app` 展示系统授权 UI；不运行 `sudo`、direct `installer`、privileged helper 或 Apple update script。
- post-handoff truth：最多五分钟轮询 CLI、receipt、service 与 safe smoke；结果区分 not-dispatched、verified、executed-unconfirmed、partial-update 与 outcome-unknown。
- Local Runtime SwiftUI：discovery / plan / outcome 独立状态，显示 source、current/target、digest、permission、interruption、running count、expiry、verification plan 与明确恢复文案。

## Apple 官方来源与版本矩阵

- Primary sources：Apple `container` README、command reference、GitHub Releases/API、`scripts/update-container.sh`，均于 2026-07-12 重核。
- 支持基线：Apple silicon + macOS 26 或更高。
- 当前 stable：1.1.0，2026-07-06 发布。
- signed asset：`container-1.1.0-installer-signed.pkg`，89,471,042 bytes。
- GitHub SHA-256：`0ca1c42a2269c2557efb1d82b1b38ac553e6a3a3da1b1179c439bcee1e7d6714`。
- 本机 read-only baseline/final：CLI 1.1.0 release commit `5973b9cc626a3e7a499bb316a958237ebe14e2ed`；receipt `com.apple.container-installer` 1.1.0；service `unregistered`。

| Lane | Current | Target | Service | Expected |
| --- | --- | --- | --- | --- |
| missing | none | 1.1.0 | not probed | install plan |
| outdated | 1.0.0 | 1.1.0 | stopped | update plan |
| current | 1.1.0 | 1.1.0 | stopped | no update |
| unsupported | 0.12.3 / non-arm64 / macOS <26 | 1.1.0 | any | blocked |
| unknown | malformed/partial evidence | 1.1.0 | unknown | blocked |
| running impact | 1.0.0 | 1.1.0 | running + exact count | review plan; execute only after explicit stop |

## CLI parity 与 outcome evidence

- `scripts/test-integration.sh --apple-runtime`：7 isolated integration tests；真实 manager + typed runner/adapter，临时 native CLI、metadata、package、receipt、tools、presenter。
- Direct fixture CLI version/status 与 Coordinator snapshot 对账；verified lane 的 CLI/receipt/smoke 均为 1.1.0/stopped。
- cancellation before handoff → not dispatched；after handoff → outcome unknown，不声称 rollback。
- CLI/receipt mismatch → partial update；handoff 后 unchanged → executed-unconfirmed；verification failure → unknown。
- metadata/host/helper/resource drift、digest/signature/presenter rejection 均 fail closed；private downloads 最终为空。
- `scripts/test-apple-runtime-ui.sh`：packaged signed `Capsule.app` 展示 fixture Local Runtime，App 内完成 plan/confirmation/handoff/post-truth；UI JSON、direct fixture CLI、receipt、service 对账，真实 runtime 前后字节一致。

## 安全与来源门禁

- 无 shell string、PATH lookup、第三方 mirror、unsigned fallback、silent install/update、password capture、mock success 或 fake rollback。
- Apple update script 可 fallback unsigned 且不比较 GitHub digest，因此不作为 Capsule updater。
- package signature 要求 trusted macOS signature、Apple Containerization signer 与 team `UPBK2H6LZM`。
- Audit 仅记录 plan/request/release/asset ID、operation、target、counts、bool 与 failure/result code；无 raw output、path、URL、digest 或 environment value。

## 已知限制与风险

- Gate 5 不提供 downgrade/rollback、background auto-update、privileged helper、service start/restart 或 Gate 6 resource actions。
- System Installer 是外部用户控制流程；退出、取消或 Installer 未完成时只能依据 fresh truth 报 unknown/unconfirmed。
- production polling 最长五分钟；超时不等于失败回滚，也不等于成功。
- Release app 目前仍是 ad-hoc signed，notarization 不属于 Gate 5。

## 最终验证状态

已通过：

| Check | Result |
| --- | --- |
| `scripts/build.sh --clean` | PASS，89.12 秒 |
| `scripts/test.sh` | PASS；Core 272 tests / 34 environment skips，App 37 tests / 2 environment skips，0 failures |
| read-only discovery parity | PASS；1 test，CLI/version/service 前后状态一致 |
| `scripts/test-integration.sh --apple-runtime` | PASS；7 isolated tests，0 failures；全部 security/drift/outcome/cleanup markers PASS |
| `scripts/test-integration.sh` | PASS；Gate 0–4 full SSH、Remote Command、Terminal、Docker 24/27、Compose 2.24/2.32、read/mutation/outcome/cleanup/secret isolation matrix |
| `scripts/test-integration.sh --benchmark` | PASS；20 Hosts × 10 measured rounds；concurrency 8 round p95 1201.06 ms（≤1500 ms），200/200 success，peak 8，0 leaked operations/channels |
| `scripts/test-apple-runtime-ui.sh` | PASS；packaged UI、fixture CLI/service/receipt parity 与 real-state preservation |
| `scripts/secret-scan.sh` | PASS；source policy 与 git diff secret scan |
| `scripts/package-app.sh` | PASS；release `build/Capsule.app` 生成并签名 |
| plist / codesign | PASS；Info.plist valid，deep/strict verification valid on disk and designated requirement satisfied |
| `scripts/launch.sh --verify` | PASS；`PASS app-launch` |
| cleanup | PASS；fixture download/process residue 为零，真实 binary/version/receipt/service 快照不变 |

一次直接调用默认 Command Line Tools 的 `swift test --filter` 在进入测试前因该工具链缺少 `XCTest` framework 而依赖扫描失败；使用仓库脚本规定的 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer` 重跑后通过。这是工具链选择错误，不是测试失败。

Apple 源码 commit `5f277a9cbf8640d166e0c166df5ebbd31bf16408` 显示 `SystemStart` 即使使用 custom app/install/log roots，仍硬编码 launchd label 与 Mach service `com.apple.container.apiserver`，因此 full integration 无法以 custom roots 伪装隔离。用户随后明确授权覆盖该约束。完整回归暂时启动默认 service，仅创建 run-scoped fixtures；脚本成功后删除全部 fixtures 并停止本次启动的 service。

恢复审计逐项比较前后快照：CLI 1.1.0/release commit、package receipt 1.1.0、binary device/inode/size/mtime、service JSON 与 status exit code 全部一致；最终 service 为 `unregistered`，无 fixture/Capsule 进程残留。未执行真实 install/update/downgrade/uninstall。

Gate 5 已满足 Verified 条件。用户随后授权 commit 与 task archive：实现提交为 `d87f26f`，parent 与四个 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`，未 push。
