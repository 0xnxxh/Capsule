# Gate 7 Local Resources 与 macOS Polish 验证证据

状态：Verified
日期：2026-07-12
基线：`main` / `d494783d2b4a09924a7780d07695e38c0a8b02c1`
实现提交：`475d738`；Trellis parent/children archived；未 push

## 决策

Go / Verified。

Gate 7 在 Gate 6 typed Apple `container` 边界上补齐 volumes、networks、registry
credential lifecycle、Dashboard、redacted Local Runtime History、Diagnostics、typed
presets 与 macOS commands/handoff。完整自动化、受控真实 mutation、Keychain 恢复、
cleanup、发布包与 packaged UI parity 均通过。

验证完成后，用户于 2026-07-12 明确授权 Git commit 与 Trellis task archive；实现提交为
`475d738`，Gate 7 parent/children 已归档至 `.trellis/tasks/archive/2026-07/`，未 push。

## 范围与代码边界

### Domain 与 command

- Volume/network read 与 detail 使用 released JSON schema family；list 为
  `volume|network list --format json`，inspect 不发明 `--format`。
- Volume/network create/delete/prune 只由 typed adapter 渲染；1.0.0/1.1.0 没有
  delete force flag，因此 Capsule 不暴露或合成 force。
- Mutation plan 绑定 binary、service、CLI/capability schema、sampled resource identity、
  dependencies、affected count、exact prune candidate set、preview 与 confirmation。
- Built-in network、in-use/attached resource、dependency drift 或 eligible-set drift 在
  dispatch 前阻断。
- 执行后重新查询 CLI truth，结果只允许 `notDispatched`、`verified`、
  `executedUnconfirmed`、`partialApplication`、`outcomeUnknown`；取消不声明 rollback。

主要实现：

- `Sources/CapsuleCore/AppleContainerResourceModels.swift`
- `Sources/CapsuleCore/AppleContainerResourceAdapter.swift`
- `Sources/CapsuleCore/AppleContainerResourceActionModels.swift`
- `Sources/CapsuleCore/AppleContainerResourceActionAdapter.swift`
- `Sources/CapsuleCore/AppleContainerResourceActionCoordinator.swift`
- `Sources/CapsuleCore/AppleContainerResourceCoordinator.swift`

### Registry credential

- Accepted `docs/adr/0003-apple-registry-credential-ownership.md`：Apple CLI Keychain
  domain `com.apple.container.registry` 是 registry secret 的唯一 owner。
- Capsule 只读取 `registry list --format json` 的 endpoint、account 与时间元数据；不读取、
  枚举、导入、显示或复制已有 secret。
- Login 使用专用 typed one-shot stdin；普通 `LocalProcessRunner` 继续禁止 stdin。secret
  不进入 argv、environment、preview、Audit、History、logs、Diagnostics、metadata、backup、
  fixture evidence 或 Git diff。
- Login/logout 在执行前绑定 endpoint、account、CLI identity、capability 与 credential
  identity；logout 不允许用同 endpoint 的不同 account 替换已确认目标。
- Authenticated push/pull 只允许 `capsule-g7-*` loopback endpoint，且 image reference 必须
  位于 exact `endpoint/runID/` path boundary；production registry fail closed。

主要实现：

- `Sources/CapsuleCore/AppleContainerRegistryAction.swift`
- `Sources/CapsuleCore/AppleContainerRegistryActionCoordinator.swift`
- `Sources/CapsuleCore/LocalRegistrySecretInputRunner.swift`
- `Sources/CapsuleCore/AppleContainerImageActionModels.swift`

### Dashboard、History、metadata 与 Diagnostics

- Dashboard 只聚合当前 inventory 的 CLI version、capability schema、service，以及
  container/image/volume/network/registry 各域的 availability、current/last-known count、
  issues 与 sampled time；不持久化 runtime truth。
- Metadata format 2 新增 bounded Local Runtime History、typed presets 与 retention
  preferences。format 1 migration 先完整 decode/validate，再 atomic replacement；失败保持
  旧文件 bytes 与旧内存 state。
- History 与 Audit 分离。History 只保存 typed action、redacted target、time、five-outcome
  result；不保存 stdin、argv、stdout/stderr、inspect JSON 或 Terminal transcript。
- Diagnostics 在导出前显示 sections 与 excluded categories；artifact 只含 runtime summary
  和 redacted History summary，默认排除 Host/IP/username/path/secret/raw command/output/
  inspect payload，并使用 atomic replacement。

主要实现：

- `Sources/CapsuleCore/LocalRuntimeDashboard.swift`
- `Sources/CapsuleCore/LocalRuntimeMetadata.swift`
- `Sources/CapsuleCore/LocalRuntimeHistoryProjection.swift`
- `Sources/CapsuleCore/LocalRuntimeDiagnostics.swift`
- `Sources/CapsuleCore/MetadataStore.swift`

### AppModel 与 macOS UI

- AppModel 复用一个 Local Runtime state owner；view 不解析 CLI JSON、不拼 argv。
- Registry `SecureField` 在 async task 创建前复制到 immutable one-shot value 并同步清空。
- Resource refresh/detail/action/log task 由 AppModel 单一持有；cancel、selection change 与
  termination 后 late result 不覆盖 winner。
- UI 提供 Dashboard、Volumes、Networks、Registries、History、Diagnostics 与 presets，
  并为主要状态和 action 提供 accessibility identifier。
- Commands：`⌘R` refresh，`⇧⌘L` show Local Runtime，`⌘.` cancel Local Runtime operation；
  normal Quit 经过 cleanup。
- Volume path 可 Reveal in Finder / Open in Terminal；handoff 只接受 validated absolute path，
  不包含 secret 或 arbitrary shell command，并保持在既有 AppKit allowlist 内。

主要实现：

- `Sources/CapsuleApp/AppModel+LocalRuntime.swift`
- `Sources/CapsuleApp/AppModel+LocalRuntimeActions.swift`
- `Sources/CapsuleApp/LocalRuntimeManagedResourcesView.swift`
- `Sources/CapsuleApp/LocalRuntimeDashboardHistoryView.swift`
- `Sources/CapsuleApp/LocalRuntimeActionView.swift`
- `Sources/CapsuleApp/CapsuleApp.swift`
- `Sources/CapsuleApp/TerminalSystemHandoff.swift`

## Apple 官方版本与 command matrix

完整 capture：
`.trellis/tasks/07-12-gate7-cli-volume-network-read/research/apple-cli-volume-network-registry-matrix.md`。

| Lane | Commit | 结论 |
| --- | --- | --- |
| Apple `container` 1.0.0 | `ee848e3ebfd7c73b04dd419683be54fb450b8779` | volume/network/registry released command 与 schema fixture 已覆盖。 |
| Apple `container` 1.1.0 | `5973b9cc626a3e7a499bb316a958237ebe14e2ed` | 与本机 `/usr/local/bin/container` 1.1.0 build `5973b9c` 一致；真实 integration lane。 |
| 2026-07-12 official source | `5f277a9cbf8640d166e0c166df5ebbd31bf16408` | 检查的 volume/network/registry path 无扩大 Gate 7 surface 的差异。 |

官方来源：

- <https://github.com/apple/container/blob/main/docs/command-reference.md>
- <https://github.com/apple/container/releases/tag/1.0.0>
- <https://github.com/apple/container/releases/tag/1.1.0>
- <https://github.com/apple/container>

Unknown version/schema 不因版本号更高而自动获得 parser 或 mutation support。

## Unit 与静态验证

最终 `scripts/test.sh`：

- CapsuleCore：363 tests，36 个受控 integration skip，0 failure。
- CapsuleApp：52 tests，2 个受控 integration skip，0 failure。

覆盖：

- volume/network model、released schema、partial/empty/unknown、exact argv；
- create/delete/prune impact、built-in/in-use、dependency/eligible-set drift；
- five outcomes、timeout/cancel、post-truth failure、Audit/History projection；
- registry normalization/list、one-shot stdin、secret redaction、login/logout drift；
- authenticated image credential drift 与 exact run-ID reference boundary；
- metadata v1→v2 migration、failed write old-state preservation、backup/restore；
- History retention/filter/clear/export、typed preset rejection、Diagnostics atomic/redaction；
- AppModel snapshot states、exact confirmation、cancel、late-result suppression、one-time secret；
- SwiftUI accessibility、menu commands 与 AppKit boundary policy。

## 受控真实 Gate 7 integration

命令：`scripts/test-gate7-local-resources.sh`
结果：exit 0。

已通过的真实 lane：

- system start；
- volume create → inspect → delete；
- exact volume prune；
- network create → inspect → delete；
- exact network prune；
- local image build；
- registry login；
- authenticated loopback image push；
- authenticated loopback image pull；
- registry login → logout；
- History/Diagnostics secret canary redaction；
- system stop；
- protected inventory unchanged；
- original service state restored；
- Keychain default/search-list restored；
- zero run-scoped residue。

### 临时 Keychain 合同

- 执行前只捕获 default/search-list 路径，不枚举已有 entry。
- 受控 lane 使用独立临时 Keychain，并只处理 exact run endpoint/account item。
- registry secret 只存在于 shell variable、FIFO/child stdin 和临时 Keychain owner；不写 argv、
  environment、普通文件或证据，使用后清零/unset。
- cleanup 后 default/search-list 均恢复为
  `/Users/hoon/Library/Keychains/login.keychain-db`。

### 真实 outcome 说明

- Volume/network create/delete/prune、registry login/logout 与 authenticated pull 由 fresh CLI
  truth 验证为 `verified`。
- Authenticated push 的 Apple CLI 没有独立 remote truth query；即使 exit 0，产品 outcome
  保持 `executedUnconfirmed`。受控 registry fixture inventory 仅证明请求到达，不把产品状态
  升格为 verified。
- Cancellation、timeout 或 cleanup failure 均不声明 rollback；任何 cleanup proof 失败都会令
  Gate 7 verification 失败。

## Gate 0–7 回归与 release matrix

| 命令 | 结果 |
| --- | --- |
| `scripts/build.sh --clean` | PASS，clean debug build。 |
| `scripts/test.sh` | PASS，Core 363 / App 52，0 failure。 |
| `CAPSULE_APPLE_DISCOVERY_INTEGRATION=1 swift test --filter AppleContainerDiscoveryIntegrationTests` | PASS，read-only CLI parity 与 runtime unchanged。 |
| `scripts/test-integration.sh --apple-runtime` | PASS，7 tests，runtime state unchanged。 |
| `scripts/test-gate6-local-runtime.sh` | PASS，Gate 6 real system/container/image lane 与 cleanup。 |
| `scripts/test-gate7-local-resources.sh` | PASS，Gate 7 real volume/network/registry/authenticated lane 与 cleanup。 |
| `scripts/test-integration.sh` | PASS，SSH/Command/Terminal/Docker 24+27/Compose 2.24+2.32、partial/unknown/timeout/cancel/cleanup lanes。 |
| `scripts/test-integration.sh --benchmark` | PASS，20 Host benchmark，所有档位 200 success、0 failure、0 leaked operation/channel。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release build 与 app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `scripts/launch.sh --verify` | PASS，isolated `CAPSULE_DATA_DIR` launch。 |
| `scripts/test-apple-runtime-ui.sh` | PASS，packaged UI、CLI/service、Gate 6 core、Gate 7 resource/dashboard parity，real state unchanged。 |

`graphify update .` 最终重建 8,248 nodes、23,127 edges、349 communities；因默认
5,000-node HTML 上限不足，本次显式使用 10,000-node limit 重新生成已跟踪的
`graphify-out/graph.html`，未接受删除生成物。

### Benchmark

环境：Apple `container` 1.1.0 `5973b9c`、20 controlled OpenSSH ports、10 measured
rounds，production concurrency 8。

| Concurrency | Round p50 | Round p95 | Host p95 | Success | Leak |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 6260.74 ms | 6474.77 ms | 6091.56 ms | 200 | 0 |
| 2 | 3253.22 ms | 3361.50 ms | 3253.10 ms | 200 | 0 |
| 4 | 1675.43 ms | 1747.40 ms | 1725.90 ms | 200 | 0 |
| 8 | 1069.23 ms | 1171.53 ms | 1099.73 ms | 200 | 0 |

并发 8 round p95 低于 Gate 0 的 1500 ms 门限；每个档位最终 active operation、transport
channel 与 session channel 均为 0。

## Packaged UI parity

最终 release bundle smoke 通过：

- `PASS packaged-local-runtime-ui-smoke`
- `PASS packaged-local-runtime-cli-service-parity`
- `PASS packaged-local-runtime-gate6-core-parity`
- `PASS packaged-local-runtime-gate7-resource-dashboard-parity`
- `PASS packaged-local-runtime-real-state-unchanged`

Fixture 在 running service 下捕获 Gate 7 resource/dashboard truth，再切换到 stopped state 验证
update safety contract。最终 direct CLI service state 与 smoke 前一致。

## Cleanup 与最终机器状态

- Apple container service：`not running and not registered with launchd`，与前置状态一致。
- User default Keychain：仅 `login.keychain-db`。
- User Keychain search list：仅 `login.keychain-db`。
- 受控 run-ID volume/network/container/image/repository/build context：零残留。
- 临时 Keychain 与此前失败/调试 run directory：零残留。
- Pre-existing container/image/volume/network inventory、registry metadata、CLI/receipt/binary
  identity 未改变。

## 已知限制与风险

- 仅发布并验证 Apple `container` 1.0.0/1.1.0 schema family；unknown future versions fail
  closed，需重新核对 official help/source/fixtures。
- Authenticated production registry mutation 不在范围；真实 authenticated lane 仅 loopback。
- Push 缺少独立 remote truth，因此保持 `executedUnconfirmed`。
- Apple Keychain ACL 行为依赖 Apple CLI/core-images executable identity；integration helper 只在
  独立临时 Keychain 中为受控 fixture 建立 exact trust，不改变用户现有 entry。
- Diagnostics 当前为 privacy-safe JSON summary，不包含 raw troubleshooting payload。
- Gate 7 提供 app menu/keyboard commands，不提供独立 `MenuBarExtra` status item 或 Command
  Palette；二者不得由文档暗示为已验证。
- 实现提交与 Task archive 已完成；push 仍需用户再次明确授权。

## 结论

Gate 7 的功能、安全、真实 CLI、cleanup、回归和发布质量门均有证据支持，可标记
`Verified`。实现提交为 `475d738`，Gate 7 parent/children 已归档；未执行 push。
