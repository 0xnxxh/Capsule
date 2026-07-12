# Gate 8 Remote Docker/Compose 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围与架构边界

本 child 将 Containers、Images 与 Compose 迁移为 Precision Workbench typed resource
tables，支持 scoped horizontal/vertical overflow、Up/Down keyboard selection、Host-bound
selection、900px split/overlay inspector、logs/stats/ports/inspect/config typed reads、
capability/version/sample context、empty/filter-empty/fresh/stale/Last-Known/unavailable 与
typed failure states。

Mutation 继续按 typed intent → immutable impact plan → bound confirmation → drift check →
execute → post-action CLI truth 执行。View 未新增 Docker command rendering、Docker TCP、
sudo/chmod/group workaround、optimistic resource mutation 或持久化 runtime snapshot；
`RemoteDockerAdapter`、Coordinator、AppModel 与 Audit/redaction owner 保持不变。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter RemoteDockerWorkbenchPresentationTests` | PASS，7 tests，0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 363 tests（36 controlled skips）与 CapsuleApp 86 tests（2 controlled skips），0 failure。 |
| `scripts/test-integration.sh --docker` | PASS；Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 全矩阵。 |
| `scripts/build.sh --clean` | PASS。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `CAPSULE_DATA_DIR=<isolated> scripts/launch.sh --verify` | PASS。 |

Docker 24/27 受控矩阵覆盖 discovery/read、AppModel/direct CLI parity、same-Host mutation
truth、Compose JSON version shapes、container start/stop/restart/kill/remove/exec、image
pull/tag/remove/prune、Compose pull/up/down/start/stop/restart/logs、cancellation、timeout、
large output、post-refresh malformed/failure、executed-unconfirmed、outcome-unknown、cleanup
与 product-runtime secret isolation；最终没有 run-scoped Docker/Compose fixture residue。

聚焦回归固定以下 presentation 合同：

- 899px 使用 overlay inspector，900px 使用 split inspector；table 默认 top-leading，
  overflow 仅发生在 table scroll scope；
- typed selection ID 始终包含 Host 与 resource identity；Host 切换清理 selection/query；
- 18 类 `RemoteDockerFailure` 和 projected SSH summaries 均有 English/简体中文 copy；
- source policy 禁止 owned Docker flows 回退到 `ContentUnavailableView`、`Form`、
  bordered prominent、system alert 或 confirmation dialog；
- explicit fixture 可投影 current、Last-Known、elevated review 和 outcome-unknown，且不启动
  SSH transport 或 Docker mutation；
- mutation review 背景 table/inspector 停止 hit testing 并从 accessibility subtree 隐藏；
  elevated plan 必须双确认后才启用 execution。

## Packaged UI 与 Design QA

视觉 fixture 只在 `CAPSULE_REMOTE_DOCKER_UI_FIXTURE=1` 时启用；它通过真实
`RemoteDockerAdapter` parser 生成 4 containers、3 images、2 Compose projects 与
4 services 的 typed snapshot，不写 metadata/Vault，也不连接 SSH 或执行 Docker command。Theme、locale 与
state 可通过独立 fixture keys 选择；生产启动不读取这些状态。

- 1440 desktop、760 narrow、Containers/Images/Compose、filter-empty、clear filter、
  inspector open/close 与 typed read/action reachability 已用 Computer Use 操作验证。
- 760×650 source prototype 与 native container inspector 使用相同 viewport、Host/resource
  与 inspector-open state 并排审查。首轮修复 table 默认横向偏移和窄窗 Inspector 只覆盖
  table 的问题；复测后 Inspector 覆盖完整 workbench，背景不接收输入且从 AX 树隐藏。
- 1180×760 Light/简体中文 Last-Known 验证显式 sample provenance、localized timeout、typed
  resource table 与 inspector；修复了重复状态标题和底层英文错误泄漏。
- 760×650 Dark/English elevated destructive review 验证 exact Host/baseline/capability、
  target/dependencies、force/remove-volume/irreversible/data-loss flags、recovery、双确认与
  disabled→enabled execution；修复了窄窗 review 后重复 Inspector 与背景 AX 暴露。

截图保存在 archived child 的 `research/`：

- `native-last-known-light-zh.jpeg`；
- `native-destructive-review-dark-en-final.jpeg`；
- `native-destructive-review-confirmed-dark-en.jpeg`。

没有未解决的 Remote Docker/Compose P0/P1/P2。

## 安全、数据与兼容结论

- snapshot、detail output、mutation outcome 仍为 runtime-only；未修改 metadata/Vault schema。
- public `RemoteDockerSnapshot` / `RemoteDockerComposeService` initializers 只暴露已有
  immutable typed fields，供 App fixture 与外部 typed construction 使用；不改变
  reducer/freshness/persistence 行为。
- capability/Host/baseline binding、credential/Known Host revalidation、drift block、bounded
  output、timeout/cancel cleanup 与 terminal Audit 失败语义均由原 owner 保持。
- recovery guidance 来自 immutable Core impact；UI 不生成命令、不保存 raw output/config/
  secret，也不把 cancellation、unconfirmed 或 unknown outcome 显示为 rollback/success。
- 未新增依赖、AppKit/WebKit 边界、生产远端 mutation 或本机 runtime mutation。
