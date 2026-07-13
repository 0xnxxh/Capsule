# Capsule 验证与发布证据

状态：SSH MVP-0、Gate 0–8 Verified
最后更新：2026-07-13

## 原则

- 能自动测就自动测；安全能力覆盖拒绝、失败、timeout 和 cancellation。
- 发布声明回指 requirement、implementation、test 和 known risk。
- `Implemented` 不自动等于 `Verified`。
- Remote Docker/Compose 或 Apple `container` 功能没有代码和真实 parity evidence 前只能标记 `Planned`；Gate 2–7 evidence 分别记录于对应 `docs/qa/gate*-evidence.md`。
- 版本更新测试不得在无隔离、无恢复方案和无用户确认时修改开发机运行时。

## 当前验证命令

```sh
scripts/build.sh --clean
scripts/test.sh
scripts/test-integration.sh
scripts/secret-scan.sh
scripts/package-app.sh
scripts/launch.sh --verify
plutil -lint build/Capsule.app/Contents/Info.plist
codesign --verify --deep --strict build/Capsule.app
```

## 当前 SSH MVP-0 matrix

| 范围 | 验收 | 证据 |
| --- | --- | --- |
| Host CRUD | add/edit/delete、duplicate validation、atomic combined mutation。 | `MetadataStoreTests` |
| Vault | create/lock/unlock/change password/damage/restore；secret isolation。 | `CredentialVaultTests`、secret scan |
| SSH auth | password/key/protected key 全部真实连接。 | `scripts/test-integration.sh` |
| Known Host | first-use、accept、reject、changed-key。 | controlled integration、UI |
| Probe | fixed read-only、bounded parse、timeout/cancellation。 | `LinuxProbeTests`、blackhole tests |
| Snapshot | success 保存，failure 保留 Last-Known。 | integration snapshot test |
| Audit | Vault/Host/Credential/connection/trust/probe/failure 可查看。 | metadata assertions、UI QA |
| Gate 0 concurrency | 20 Host、生产并发 8、同 Host/轮次不重叠、取消无迟到写入。 | `HostRefreshCoordinatorTests`、`BackgroundRefreshSchedulerTests` |
| Gate 0 freshness | 10 分钟边界、future/restored stale、Last-Known/unavailable、失败保留 last success。 | `SnapshotFreshnessTests`、`MetadataStoreTests`、`BackupRestoreTests` |
| Gate 0 probe | input/output/exit/timeout/cancel/exactly-once/resource cleanup。 | `SSHProbeContractTests`、真实 SSH integration |
| Gate 0 recovery | metadata 默认无 secret；Vault 独立 staged/atomic restore；磁盘/内存 envelope、KDF、UUID/kind、`0700`/`0600`、失败原子性。 | `BackupRestoreTests`、`VaultBackupRestoreTests`、secret scan |
| Performance | 20 Host concurrency 1/2/4/8；生产 8 的 round p95 ≤ 1500 ms。 | `scripts/test-integration.sh --benchmark`、Gate 0 evidence |

真实 SSH integration 由本机 Apple `container` CLI 创建受控 Linux SSH fixture；这只证明测试 orchestration，不证明 Apple `container` 产品功能。

完整历史证据：`docs/qa/release-evidence-mvp0.md`。

Gate 0 当前与最终验证证据：`docs/qa/gate0-ssh-foundation-evidence.md`。

## Remote Command 与 Command Snippet matrix

状态：`Verified`

- preview Host/command 与实际发送请求完全一致。
- stdout、stderr、exit status、duration 分离。
- timeout、active cancellation、remote non-zero exit 和 transport failure 分类。
- output bound/backpressure、invalid encoding、large output。
- variable validation、environment restriction、risk confirmation。
- `apt update` 在受控 Linux fixture 中验证 success/non-zero/cancel，不对开发者真实服务器执行。
- secret canary 不进入 metadata、Audit、log 或 Command History。
- packaged app 在 loopback controlled SSH fixture 中完成 manual/Snippet preview、确认、execute/cancel、trust 与 unsaved-passphrase resume、结构化结果、secret redaction 和 environment blocking。
- one-time passphrase 在创建 async `Task` 前复制并清空 UI state；App-layer regression 与真实 SSH integration 均覆盖该边界。

证据：`RemoteCommandRequestTests`、`RemoteCommandOutputTests`、`RemoteCommandServiceTests`、`CommandSnippet*Tests`、`RemoteCommandCoordinatorTests`、`OneTimeSecretInputTests`、controlled OpenSSH/APT integration、packaged UI E2E 与 `docs/qa/gate1-remote-command-evidence.md`。

## Interactive SSH Terminal matrix

状态：`Verified`

- PTY allocate、shell ready、stdin/stdout round trip。
- resize propagation、large stream backpressure、keepalive。
- multi-line/control-character paste confirmation。
- local close、remote exit、network disconnect、app termination cleanup。
- credential/trust failure 不创建假 session；transcript 默认不持久化。
- immutable request identity、same-request trust/passphrase resume 和 new-request reconnect。
- emulator offline resource/checksum/license、no navigation/network/local side effect、parser acknowledgement backpressure。
- every outcome 后 operation/transport/PTY/pending work 为 0；secret/transcript canary 不进入 metadata、Audit、logs、fixture evidence 或 git diff。

## Remote Docker 与 Compose matrix

状态：Gate 3 Discovery / Read `Verified`；Gate 4 Mutation `Verified`

### Discovery / Read

- Docker missing、daemon stopped、permission denied、unsupported output。
- Engine 与 Compose version/capability fixtures。
- image/container/logs/stats/inspect/ports 与同时间 CLI parity。
- Compose projects/services/containers/config summary parity。
- malformed/partial output rejection、sampledAt/stale state。
- Docker 24.0.9 / Compose 2.24.7 与 Docker 27.5.1 / Compose 2.32.4 真实 daemon/CLI lane。
- binary missing、daemon stopped、permission denied、Compose unavailable、unsupported version/output、parser failure、SSH trust/credential/transport/timeout/cancellation 分别验证。
- AppModel same-request trust/passphrase resume、Host selection cancellation、late-result rejection 与 runtime-only Last-Known state。
- packaged UI 对同一 controlled Host 显示 Current sample、Host identity、版本/能力、1 image、6 containers、Compose project/services/container names；Inspect full ID 与 CLI 一致，Compose config summary 可读取。

证据：`RemoteDockerAdapterTests`、`RemoteDockerRequestTests`、`RemoteDockerFreshnessTests`、`RemoteDockerServiceTests`、`RemoteDockerCoordinatorTests`、`AppModelRemoteDockerTests`、`RemoteDockerIntegrationTests`、`RemoteDockerAppIntegrationTests` 与 `docs/qa/gate3-remote-docker-read-evidence.md`。

### Mutation（Gate 4）

- typed action preview 等于实际远端命令，且绑定正确 Host/resource。
- container start/stop/restart/kill/remove/exec 后重新查询 truth。
- image pull/tag/remove/prune 的 in-use/space impact。
- Compose pull/up/down/start/stop/restart/logs；`down` 的 services/networks/volumes impact。
- failure 保留旧 snapshot 并标记未完成 post-action confirmation。
- 不使用 Docker TCP API，不自动 sudo/chmod/group mutation。
- immutable plan/confirmation、state/capability/dependency/config drift、四态 result 与 non-interactive exec。
- Docker 24.0.9/Compose 2.24.7 与 Docker 27.5.1/Compose 2.32.4 的全部 mutation action 真实 SSH parity、non-zero partial application、timeout/cancellation/large output、post-refresh failure 与 cleanup。
- AppModel start/stop mutation result、snapshot 与同一 Host direct CLI truth 对账。
- packaged UI 在受控 Docker 24 lane 验证 container start；在 Docker 27 lane 验证 exact image tag/remove 与 Compose stop/start，显示结果与 direct CLI truth 对账。
- bounded-output regression 覆盖 NIOSSH receive-window 边界：超限停止累积、等待 channel 终态返回 explicit failure，不从 read callback 主动 close。

证据：`RemoteDockerMutation*Tests`、`AppModelRemoteDockerTests`、`RemoteDockerAppIntegrationTests`、`scripts/test-integration.sh --docker` 与 `docs/qa/gate4-remote-docker-mutation-evidence.md`。

## Apple container version management matrix

状态：`Verified`

- missing、unsupported、outdated、current、unknown 状态 fixtures。
- installed/current/target version parsing 与官方 update metadata 验证。
- source authenticity/integrity failure 必须阻止安装或更新。
- update plan 展示权限、service interruption、running container impact。
- 无确认不执行；cancel 不改变 installed state。
- success 后重新验证 binary version、service status 和关键 CLI smoke path。
- installer failure、partial update、service restart failure 与不支持 rollback 明确报告。
- 所有测试优先使用隔离 fixture；任何真实本机 mutation 需单独人工门禁和恢复记录。

当前证据：Core/AppModel unit、只读 discovery parity、`scripts/test-integration.sh --apple-runtime`、`scripts/test-apple-runtime-ui.sh` 与 Gate 0–4 full `scripts/test-integration.sh` 均通过。完整回归在用户明确授权下暂时启动/停止默认 service；最终 version/commit、receipt、binary identity、service JSON/exit code 与前置快照一致，service 恢复为 `unregistered`。

## Local Apple Container resource matrix

状态：`Verified`

- Discovery：binary/macOS/architecture/version/service/capabilities。
- Read：container/image list/detail/inspect/stats/logs；empty/unavailable/stale/last-known/partial/unknown。
- Mutation：system/container/image preview=executed argv、exact impact、timeout/cancellation、drift、post-refresh 与 five outcomes。
- Run/build：run-ID scoped APFS-clone app-root、local build context、streaming output/backpressure、loopback anonymous push/pull。
- Gate 6 resources：protected pre-existing container/image inventory、prune guard、zero run-scoped residue、anonymous loopback registry 与 packaged UI CLI identity parity。
- Gate 7 resources：volume/network list/detail/inspect/create/delete/prune、dependency/eligible-set drift、registry list/login/logout 与 authenticated loopback push/pull。
- Gate 7 workflow：Dashboard、metadata v1→v2、bounded redacted History、typed presets、Diagnostics preview/export、keyboard/menu/accessibility 与 Finder/Terminal handoff。
- Clean build、Core 363/App 52 tests、只读 discovery、Gate 5 isolation、Gate 6/7 controlled real CLI、full integration、20-host benchmark、secret scan、package/plist/codesign、isolated launch 与 packaged UI parity 全部通过。

Gate 7 完整证据：`docs/qa/gate7-local-resources-macos-polish-evidence.md`。

## Gate 8 Design Foundation

状态：`Verified / Archived`

- semantic Dark/Light tokens、app-target appearance/language preferences、English/简体中文
  String Catalog 与 shared Capsule-visible primitives 已实现；未修改 metadata schema。
- Settings proof surface 可在运行中即时切换 theme/locale；Terminal theme 可在不替换
  SSH request、WebView 或 session 的条件下 live update。
- 当前已通过 foundation/Terminal focused tests、全量 unit（Core 363 / App 63）、debug
  build、secret scan、release package、plist、codesign、isolated launch 与原生 Computer
  Use proof；证据已收敛，child 已归档。

完整证据：`docs/qa/gate8-design-foundation-evidence.md`。

## Gate 8 Responsive Shell

状态：`Verified / Archived`

- Application Sidebar、Host Rail/Header/Tabs 与 Local Runtime subnav 在 760/960/1180/1440
  宽度按同一 breakpoint projection 切换 split、rail、drawer 与 overlay inspector。
- 480/600/650/760 短窗保持内容滚动、modal footer 与 exit model 可达；无窗口级横向
  overflow。
- `Command-K`、`Command-R`、`Command-.`、Escape、drawer focus/return、AX labels 与 stable
  identifiers 有 presentation/source-policy 与 packaged UI 证据。

完整证据：`docs/qa/gate8-responsive-shell-evidence.md`。

## Gate 8 Hosts & Security

状态：`Verified / Archived`

- Host overview/editor、Vault、Known Host、passphrase、Host deletion 与 metadata/Vault
  backup/restore 使用 shared Capsule surfaces，fresh/stale/Last-Known/offline/never/loading/
  filter-empty 互不混写。
- credential、trust、typed error、Audit 与 staged atomic persistence owner 未移动到 View；
  locked/wrong/damaged/missing 和 changed-key 继续 fail closed。
- focused/full unit、真实 SSH security regression、package/sign/isolated launch 与 packaged
  同状态 Design QA 已通过。

完整证据：`docs/qa/gate8-hosts-security-evidence.md`。

## Gate 8 Commands & Terminal

状态：`Verified / Archived`

- Remote Command composer、immutable review、执行/取消与 structured stdout/stderr/
  exit/duration/failure/Audit warning 已迁移到 shared Capsule surfaces；preview 与执行继续
  使用同一 request。
- Terminal toolbar、live size、paste review、handoff、truncation、failure/outcome 与
  reconnect 已迁移；transport start failure 与 emulator failure 分离，dispose 不产生假失败。
- 15 类 Terminal failure 均有 English/简体中文 copy；one-shot exec 与 PTY owner 不变。
- focused/full unit、受控 SSH/APT/PTTY/resilience、debug build、secret scan、package、
  plist、codesign、isolated launch 与 packaged UI/source comparison 已通过。

完整证据：`docs/qa/gate8-commands-terminal-evidence.md`。

## Gate 8 Remote Docker & Compose

状态：`Verified / Archived`

- Containers/Images/Compose typed tables、keyboard selection、scoped overflow、
  split/overlay inspector 与 logs/stats/ports/inspect/config typed reads 已迁移。
- discovery/capability/version/sample、empty/filter-empty、fresh/stale/Last-Known/
  unavailable 与 Docker/SSH failure copy 可见且 English/简体中文完整。
- mutation draft、immutable impact、双确认、drift/pre-dispatch failure、executing、
  verified、executed-unconfirmed 与 outcome-unknown 使用 shared Capsule surfaces。
- Docker 24.0.9/Compose 2.24.7 与 Docker 27.5.1/Compose 2.32.4 的 read、App/CLI
  parity、container/image/Compose mutation、cancel/timeout/unconfirmed/unknown、cleanup
  和 secret isolation 全部通过。
- full unit、clean build、secret scan、release package、plist、codesign、isolated launch、
  packaged Computer Use 与同尺寸 prototype comparison 已通过。

完整证据：`docs/qa/gate8-remote-docker-compose-evidence.md`。

## Gate 8 Local Runtime

状态：`Verified / Archived`

- Dashboard、Containers、Images、Volumes、Networks、Registries、System、History 与
  Diagnostics 已迁移到同构 typed workbench；899/900px overlay/split inspector、筛选、
  scoped overflow 与 stable identity 已固定。
- current、partial、stale、Last-Known、unavailable、filter-empty 与 typed failure 保留
  per-domain provenance/issues；CPU 单点累计 counter 明确投影为 CPU time。
- resource/update mutation 继续使用 immutable exact plan、双确认、drift、bounded
  ProcessRunner、five outcomes 与 post-action truth；registry secret 保持 view-local one-shot。
- focused/full unit、controlled Apple runtime、packaged Gate 6/7 parity、clean build、secret
  scan、package、plist、codesign、isolated launch 与同状态 packaged Design QA 已通过。

完整证据：`docs/qa/gate8-local-runtime-evidence.md`。

## Gate 8 Tools & Settings

状态：`Verified / Archived`

- Command Snippets library/editor 使用 typed risk/environment/variable 定义、搜索筛选、
  split/overlay inspector、删除复核与 shared editor；timeout 明确为执行请求阶段选择，
  secret variable 不允许默认值且不进入显示、Audit 或 metadata execution history。
- Global/Host Audit 只消费 redacted `AuditRecord`，提供 summary/outcome/kind/Host scope，
  empty/filter-empty 与 global clear review；不展示或导出原始命令、输出、终端数据或密钥。
- Settings General/Security/Local Data/Terminal 四区导航完整；appearance/language、probe
  timeout、Vault manage/lock、metadata export/restore 和 Audit clear 绑定真实操作。
- Background refresh、Known Host fail-closed、5,000-row terminal scrollback、theme mapping、
  paste review/64 KiB limit 与 transcript non-persistence 是固定合同，只读展示而非假开关。
- focused security/persistence/backup regressions、全量 unit、clean build、secret scan、release
  package、plist、codesign、isolated launch 与 Dark/Light、English/简体中文、1280/760px
  packaged 原型 comparison 已通过；无未解决 P0/P1/P2。

完整证据：`docs/qa/gate8-tools-settings-evidence.md`。

## Gate 8 Integration & Release QA

状态：`Verified / Archived`

- Core 364 / App 105 全量 unit 通过；clean build、source/secret scan、package、plist、
  codesign 与 isolated launch 通过。
- 完整 SSH/Command/PTTY/Docker 24+27/Compose 2.24+2.32 integration 通过；Apple
  runtime Gate 5–7 controlled lanes、inventory/service/Keychain restoration 与零残留通过。
- 20 Host benchmark 连续两次通过：round p95 1132.7415 ms 与 1126.092625 ms。
- 最终同状态设计/可访问性审计覆盖 Host、Docker、Local Runtime、Settings、200% text
  与 destructive review；共享 modal scrim P2 修复后无未解决 P0/P1/P2。
- 四条执行边界、runtime-only truth、immutable request、drift、redaction、timeout/
  cancellation 与 cleanup 合同无回归。

完整证据：`docs/qa/gate8-integration-release-evidence.md`。

## 文档一致性检查

- 六项用户目标在 product brief、requirements、roadmap、PLAN/TASKS 中均可定位。
- `Verified` 当前用于 Host/Vault/trust/probe/Audit、单 Host Remote Command、Command Snippets、Interactive SSH Terminal、Remote Docker Read/Mutation、Local Apple Container Gate 5–7 与 Gate 8 Precision Workbench 原生 UI/UX。
- 正式文档不得继续把 Remote Host、Compose 或 Apple `container` version update 写为产品非目标。
- Remote Docker/Compose 与 Local Apple Container 不得写成共享 adapter/resource model。

## Release evidence template

```md
# Release Evidence

版本：
日期：
范围：

## Requirements
- ...

## Automated checks
- command / result / duration

## Manual checks
- ...

## Security and privacy
- ...

## Known risks
- ...

## Decision
- Go / No-go
```
