# Gate 6 Local Apple Container Core Evidence

状态：Verified
日期：2026-07-12
任务起始基线：`main` / `53ae2d6378a2`
最终验证 HEAD：`main` / `d20d8afe403a`（用户并行提交，仅修改 `AGENTS.md`）

决策：Go / Verified。本文只记录已捕获结果；Trellis parent/children 保持未归档，Git changes 保持未暂存、未提交、未 push。

## 范围与边界

Gate 6 实现：

- system service status/start/stop；start argv 固定包含 `--disable-kernel-install`。
- containers list/detail/logs/stats/inspect/run/start/stop/kill/delete。
- images list/pull/build/inspect/tag/push/delete/prune。
- immutable typed request/impact/confirmation；preview 与 execution 同源。
- 执行前重验 CLI binary identity、1.0/1.1 capability surface、service、resource/dependency、build/config/reference identity；drift 阻断。
- 执行后重新读取 CLI truth，区分 `notDispatched`、`verified`、`executedUnconfirmed`、`partialApplication`、`outcomeUnknown`。
- streaming bounded buffering/backpressure、truncation、timeout、cancellation、termination status、exactly-once cleanup。
- AppModel/SwiftUI 状态分离、destructive impact、Audit、packaged UI CLI parity。

Gate 7 保留 volumes、networks、registry login/logout 与 credential management、Dashboard、Command History、Diagnostics 和 macOS polish。

Authenticated/unclassified registry workflow 在 Gate 7 credential contract 前 fail closed。Capsule 不读取、导入或保存 Apple registry secret；唯一允许的 integration push/pull 是随机 run-ID 的 anonymous loopback registry。

## 官方来源与版本矩阵

2026-07-12 重新核对：

- Apple `container` README：`/tmp/capsule-apple-container-1.1.0/README.md`。
- command reference：`/tmp/capsule-apple-container-1.1.0/docs/command-reference.md`。
- 1.1.0 source tag：commit `5973b9cc626a3e7a499bb316a958237ebe14e2ed`。
- current source clone：commit `5f277a...`（研究时捕获）。
- 1.0.0 source tag：commit `ee848e3...`。
- installed CLI：`/usr/local/bin/container` version `1.1.0`、commit `5973b9c`、SHA-256 `1286e238...`。
- package receipt：`com.apple.container-installer` version `1.1.0`。

Proven CLI surfaces：

| Family | Typed argv shape |
|---|---|
| System | `system status --format json`; `system start --disable-kernel-install ...`; `system stop` |
| Containers | `list --all --format json`; `inspect`; `logs`; `stats --format json --no-stream`; `run/start/stop/kill/delete` |
| Images | `image list --format json --verbose`; `image pull`; top-level `build`; `image inspect/tag/push/delete/prune` |

关键官方源码事实：

- `SystemStart.swift` 在 vminit/snapshot 缺失时可能 pull，即使 kernel install 被禁用；因此 Capsule start readiness 先验证 exact vminit index/manifest/snapshot 与 default kernel。
- `BuilderStart.swift` 使用固定 `buildkit` container；真实 build 测试必须运行在隔离 app-root，不能触碰用户 store。
- `ClientImage.swift` 会读取 registry env/Keychain auth，并按 `registry.domain` normalize references；Gate 6 registry fail closed，tag plan 绑定 canonical target 并重验 config drift。
- `ImagePrune` 基于底层 image store；Capsule impact 包含 hidden infrastructure images，真实验证若发现任何非 run-ID target 就阻断 prune。

## 已捕获验证

### Unit / AppModel / Presentation

- `AppModelLocalRuntimeTests`：8 tests passed。
- `LocalRuntimePresentationTests`：4 tests passed。
- `AppleContainerSystemActionTests`：4 tests passed。
- `AppleContainerImageReferenceResolverTests`：2 tests passed。
- `AppleContainerImageCoordinatorTests`：8 tests passed。
- 最终 `scripts/test.sh`：Core 330 tests（35 gated skips）+ App 45 tests（2 gated skips），0 failures。
- `CAPSULE_APPLE_DISCOVERY_INTEGRATION=1` 只读 CLI parity：1 test，0 failures；runtime state unchanged。

覆盖：same immutable plan/confirmation、last-known retention、no late write、registry/config drift、stream truncation/cancellation、large output、partial/unknown outcomes、Audit ordering、fixture-root security guards。

### Packaged UI parity

`scripts/test-apple-runtime-ui.sh` 已通过：

- `PASS packaged-local-runtime-ui-smoke`
- `PASS packaged-local-runtime-cli-service-parity`
- `PASS packaged-local-runtime-gate6-core-parity`
- `PASS packaged-local-runtime-real-state-unchanged`

Packaged App 的 Gate 6 Core 绑定同一 fixture executable identity、CLI `1.1.0` / commit、service state 与 resource availability；真实 CLI/receipt/binary/service 前后只读快照一致。

### Controlled real CLI integration

`scripts/test-gate6-local-runtime.sh` 第二轮已通过：

- system start/stop、build stream、image inspect。
- container run/inspect/logs/stats/stop/start/kill/delete。
- image tag、anonymous loopback push（`executedUnconfirmed`）、delete、pull。
- prune protected-inventory block。
- Audit terminal evidence。
- protected user inventory unchanged、original service restored、zero run-scoped residue。

捕获 PASS markers：

```text
PASS gate6-real-system-start
PASS gate6-real-image-build-stream
PASS gate6-real-image-inspect
PASS gate6-real-container-run-inspect-logs-stats
PASS gate6-real-container-lifecycle
PASS gate6-real-image-push-executed-unconfirmed
PASS gate6-real-loopback-push-pull
PASS gate6-real-prune-protected-inventory-block
PASS gate6-real-run-scoped-resources-absent
PASS gate6-real-system-stop-audit
PASS gate6-real-protected-inventory-unchanged
PASS gate6-real-service-state-restored
PASS gate6-real-zero-run-scoped-residue
PASS gate6-real-controlled-integration
```

真实验证使用 APFS clone 的 `capsule-g6-*` app-root 和 loopback OCI registry；没有 install/update/downgrade/uninstall，没有 external production registry push。原始 service `unregistered`，结束后恢复 `unregistered`。

第一次真实 run 在 tag post-truth 发现官方 reference normalization 差异并失败；trap 恢复 service，用户原 `state.json` 与完整 file inventory 前后相同。修复后第二轮通过。该失败没有被计为成功或 rollback。

### Full regression / release matrix

- `scripts/build.sh --clean`：PASS。
- `scripts/test.sh`：Core 330 / App 45，0 failures。
- `scripts/test-integration.sh --apple-runtime`：7 tests，0 failures；fixture cleanup 与 real-state unchanged。
- `scripts/test-gate6-local-runtime.sh`：真实 CLI matrix PASS，73.453 seconds；protected inventory unchanged、service restored、zero residue。
- `scripts/test-integration.sh`：Gate 0–5 SSH/Command/Terminal/Docker 24+27/Compose 2.24+2.32 read/mutation/outcome/cleanup/secret-isolation lanes PASS。
- `scripts/test-integration.sh --benchmark`：20 hosts，concurrency 1/2/4/8 各 200 successes、0 failures、0 leaked operations/channels；concurrency 8 round p95 1204.51 ms。
- `scripts/secret-scan.sh`：source-policy 与 git-diff secret scans PASS。
- `scripts/package-app.sh`：release package PASS；`plutil -lint` 与 `codesign --verify --deep --strict` PASS。
- isolated `CAPSULE_DATA_DIR` + `scripts/launch.sh --verify`：`PASS app-launch`。
- `scripts/test-apple-runtime-ui.sh`：packaged UI smoke、CLI/service parity、Gate 6 Core parity、real-state unchanged 全部 PASS。
- 最终 `/usr/local/bin/container system status --format json`：`unregistered`；`capsule-g6-*` 临时目录与 run-scoped resources 无残留。

验证环境使用仓库约定的 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`。一次直接使用 CommandLineTools 的只读 test build 因缺失 XCTest framework 未进入测试；按仓库工具链重跑后通过，不计为产品失败。

## 限制与风险

- Push 没有独立 remote registry truth，因此 exit 0 仍为 `executedUnconfirmed`，不标 `verified`。
- Authenticated registry、credentials、volumes、networks、Dashboard/history/Diagnostics/polish 仍为 Gate 7。
- Real prune 在 clone 中发现非 run-ID / infrastructure candidates，按保护合同阻断，未执行 destructive prune；typed prune 的 exact candidate/post-truth 由 unit fixture 验证。
- Gate 6 Trellis tasks 已满足验收并标记 completed，但按用户明确限制未 archive；Git changes 未 add/commit/push。
