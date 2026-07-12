# Gate 8 Local Runtime 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围与架构边界

本 child 将 Dashboard、Containers、Images、Volumes、Networks、Registries、System、
History 与 Diagnostics 迁移为一致的 Precision Workbench：typed resource table、筛选、
899/900px overlay/split inspector、typed mutation form、exact-plan review、progress、five
outcomes 与 post-action truth refresh。

AppModel 与 CapsuleCore 继续拥有 discovery、每域 snapshot/provenance/issues、CLI
version/capability/binding、immutable plan、drift、Audit、bounded history/diagnostics 与
ProcessRunner。View 不拼 argv、不执行 shell、不乐观修改 runtime truth；registry secret
只存在于 view-local `SecureField`，通过既有 one-shot stdin 边界提交。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter LocalRuntimeWorkbenchPresentationTests` | PASS，10 tests，0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 363 tests（36 controlled skips）与 CapsuleApp 96 tests（2 controlled skips），0 failure。 |
| `scripts/test-integration.sh --apple-runtime` | PASS；7 update integration tests、direct CLI parity、drift/integrity、cancel/partial/unconfirmed/unknown、cleanup 与真实状态不变。 |
| `scripts/test-apple-runtime-ui.sh` | PASS；packaged UI smoke、CLI/service、Gate 6 core、Gate 7 resources/dashboard parity 与真实状态不变。 |
| `scripts/build.sh --clean` | PASS。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `CAPSULE_DATA_DIR=<isolated> scripts/launch.sh --verify` | PASS。 |

聚焦回归固定以下 presentation 合同：

- 899px 使用 overlay inspector，900px 使用 split inspector；resource selection 保留
  container/image/volume/network/registry typed identity；
- current、Last-Known 与 destructive review fixture 来自同一 typed inventory/plan，
  不启动 Local ProcessRunner 或 mutation；
- owned Local Runtime 静态/动态文案和全部 typed failure 均解析为 English/简体中文；
- owned flows 禁止回退到 `ContentUnavailableView`、`Form`、system alert、confirmation
  dialog 或 bordered prominent；
- CPU 累计微秒明确格式化为 CPU time；单点 counter 不伪装成缺少 delta 的利用率；
- elevated irreversible/data-loss plan 必须 exact-plan 与 impact 双确认后才允许 execution。

## Packaged UI 与 Design QA

视觉 fixture 只在 `CAPSULE_LOCAL_RUNTIME_UI_FIXTURE=1` 时启用。它生成 4 containers、
3 images、3 volumes、2 networks、2 registries、current/Last-Known/review/outcome-unknown
typed states，不写 metadata/Vault，不调用真实 `container`，也不改变生产 refresh 路径。

- 1440×900 Light/简体中文 Containers 与原型同状态比较：三栏信息架构、筛选、主操作、
  状态条与 table 密度一致；native 保留 exact sample provenance 与 typed state。
- 760×600 Dark/English drawer 与原型同状态比较：Application Sidebar 保持可见，drawer
  有 scrim/close/Escape，初始焦点为 Close，九个 domain 均可达。
- 1180×760 Light/简体中文 Last-Known：保留 4 行资源、上次成功采样、typed timeout 与
  每域 Last-Known 标签；没有把失败投影为空成功。
- 1440×1024 Dark/English destructive review 与原型同状态比较：exact executable/argv、
  target/dependencies、running/in-use/force/irreversible/data-loss/recovery、双确认与
  disabled→enabled execution 均可见；未点击 execution。

最终截图、comparison 说明与关闭项随 archived child 的 `research/` 一并提交。没有未解决的
Local Runtime P0/P1/P2。

## 安全、数据与兼容结论

- runtime resource/detail/action truth 仍为 runtime-only；未修改 metadata/Vault schema。
- `LocalVolumeSummary/Detail` 与 `LocalNetworkSummary/Detail` public initializers 仅开放已有
  immutable typed fields，供 App typed fixture 构造，不改变 parser/coordinator/persistence。
- absolute executable + argv、allowlisted environment、bounded output、timeout/cancel/
  cleanup、drift、five outcomes 与 post-refresh owner 均保持原 Core 边界。
- History/Diagnostics 不保存 argv、stdin、stdout/stderr、inspect JSON 或 registry secret；
  cancellation/unconfirmed/unknown 不显示为 rollback 或成功。
- 未新增依赖、AppKit/WebKit 边界、生产远端 mutation 或未受控本机 runtime mutation。
