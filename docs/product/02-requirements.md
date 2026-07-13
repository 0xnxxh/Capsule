# Capsule 需求规格

状态：Active
最后更新：2026-07-12

## 状态规则

- `Verified`：当前代码和证据支持。
- `Implemented`：代码存在，但不能单独表示发布质量门通过。
- `Planned`：后续 Gate 的验收合同，不代表已实现。

## R1. 添加与管理 SSH Server

状态：`Verified`

作为用户，我可以保存 Host 地址、端口、用户名、环境、标签和凭据引用，并编辑或删除 Server。

验收：Host validation、duplicate detection、atomic mutation、credential cascade 和 UI empty/error states 有测试或发布证据。

## R2. 安全保存并使用 SSH 凭据

状态：`Verified`

作为用户，我可以使用 password、private key 或 private key + passphrase authentication，并通过 Capsule Encrypted Credential Vault 管理 secret。

验收：三条认证路径真实连接；Vault 重启后 locked；secret 不进入 metadata、日志、Audit 或临时明文文件；locked/wrong/damaged/missing 分别显式失败。

## R3. 快速查看 SSH Server 状态

状态：`Verified`

作为用户，我可以查看 reachability、latency、CPU、memory、root disk、uptime、采样时间和错误原因。

验收：Remote Probe 只运行固定只读命令；状态区分 fresh/stale/Last-Known/unavailable/never-refreshed；10 分钟以上样本不显示为实时；支持 timeout、cancellation 和 tracked-resource cleanup。

## R3.1 SSH Foundation Hardening

状态：`Verified`

- 20 Host 受控 benchmark 可重复运行；生产并发 8，参考环境 round p95 ≤ 1500 ms，连续两次通过。
- background refresh 仅在 active scene + unlocked Vault 运行，立即一轮后每 5 分钟；同 Host 与轮次均不重叠。
- scene inactive、Vault lock、Host delete、restore 和 model shutdown 取消并等待 cleanup。
- metadata backup 默认不含 secret；恢复 snapshot 持久化来源并保持 stale，encrypted Vault 备份独立显式；恢复前验证 password/envelope/KDF/UUID/credential kind，失败不改变当前数据。

## R4. 明确信任与本地审计

状态：`Verified`

作为用户，我可以确认首次 host key、拒绝未知 key、阻断 changed key，并查看不含 secret 的 Audit Record。

## R5. 执行 Remote Command 与 Command Snippet

状态：`Verified`

作为用户，我可以选择目标 Host，发送一次性命令或带变量的 Command Snippet，例如 `apt update`。

验收：

- 执行前展示 Host、渲染后命令、风险级别和环境限制。
- 结果区分 stdout、stderr、exit status、timeout 和 cancellation。
- Snippet variables 有类型/必填校验；高风险操作必须再次确认。
- output 有上限或 backpressure；secret 在 owner 层 redacted。
- preview 与实际发送内容来自同一个 command model，执行写入 Audit。
- secret variable 只在执行时输入；metadata、backup、Audit 和结果展示只保留 redacted/非秘密字段。
- 所有 terminal state 返回前 transport/session/operation 为 0；Vault lock、Host mutation、restore 和 shutdown 等待终态 Audit 完成。

## R6. 交互式 SSH Terminal

状态：`Verified`

作为用户，我可以在 Capsule 内打开目标 Host 的交互式 SSH Terminal 并进行操控。

验收：

- 使用 PTY session，支持 terminal resize、keepalive、disconnect 和显式 close。
- trust、credential、network 和 remote exit 分别显示。
- paste safety、large output 和 session cleanup 有测试。
- 同时只允许一个可见的单 Host 前台 session；trust/passphrase resume 使用同一 immutable request，reconnect 创建新 request。
- output 是单一 PTY byte stream；scrollback/pending bytes 有界，淘汰时显示 truncation，transcript/input/output 默认不持久化。
- 关闭 Terminal、切换 Host、Vault lock、Host mutation、restore 和 shutdown 必须终止并等待 SSH/Audit cleanup。
- Open in Terminal 只作为辅助 handoff，不替代内置终端需求。

## R7. 查看远端 Docker 与 Compose

状态：`Verified`

作为用户，我可以通过 Host 的 SSH 连接查看远端 Docker images、containers 和 Compose projects。

验收：

- 分别检测 Docker binary、daemon access、Engine version、Compose availability/version。
- 支持 images、running/stopped containers、logs、stats、ports、inspect。
- 支持 Compose projects、services、containers 和 config summary。
- UI 与目标 Host 同时间 CLI 输出可对账；stale 数据显示采样时间。
- 不要求 Docker TCP API，不自动修改远端权限或安装组件。
- 每个 request/result/resource 绑定 Host ID；sampled resource 携带 `sampledAt` 与 capability schema/version。
- binary missing、daemon unavailable、permission denied、unsupported version/output、parser failure 与 SSH trust/credential/transport/timeout/cancellation 分别显示。
- runtime snapshot 只作内存 sampled cache；失败保留 Last-Known 并标记 error，不建立第二套权威资源数据库。
- Gate 3 不包含 start/stop/remove/pull/up/down/exec 等 mutation；这些操作仍属于 R8/Gate 4。

## R8. 管理远端 Docker 与 Compose

状态：`Verified`

作为用户，我可以操作 containers、images 和 Compose projects。

验收：

- Container：start、stop、restart、kill、remove、exec。
- Image：pull、tag、remove、prune。
- Compose：pull、up、down、start、stop、restart、logs。
- 每个 request 绑定 Host ID、resource/project identity、capability version 和基准 `sampledAt`；confirmation 绑定同一 immutable request/impact，UI 不显示或拼接 shell string。
- destructive action 展示 Host、对象、ID、状态、affected count、dependencies、force flag、不可逆性与恢复方式；Compose 额外展示 projects/services/containers/networks/volumes 与数据丢失风险。
- 执行前重新验证 Host、credential、known-host、capability、资源状态与依赖；任何 drift 阻止发送并要求重新 preview。
- mutation 后重新查询远端 CLI truth；区分 verified、remote command 已执行但 truth 未确认、outcome unknown 与 not dispatched。
- cancellation 不声明 rollback；可能已 dispatch 时尝试安全 refresh。exec 仅支持 non-interactive executable + argv，不提供 PTY/stdin/shell textarea。
- 所有输出受 timeout、cancellation 和大小边界约束，结果只保存在内存；不自动安装 Docker/Compose、不使用 Docker TCP API、sudo fallback 或 permission workaround。

## R9. 发现与管理 Apple container 版本

状态：`Verified`

作为用户，我可以知道本机是否支持 Apple `container`、当前安装和运行状态，并管理其安装与更新。

验收：

- binary、macOS、architecture、installed version、service 和 command capability 分开报告。
- 更新检查只使用进入开发时重新确认的 Apple 官方来源和官方版本语义。
- 安装/更新前展示 current/target version、来源、权限要求、预计 service interruption 和受影响 running containers。
- 用户明确确认后才执行；禁止静默自动安装或更新。
- 执行失败展示真实 command/exit status/stderr；更新后重新验证 version、service 和关键 CLI smoke path。
- 只有官方机制能可靠支持时才提供 downgrade/rollback；否则明确标记不支持。

实现证据：typed discovery、official stable signed metadata/digest/signature、immutable plan/confirmation、两阶段 drift、System Installer handoff、post-update CLI/receipt/service/smoke truth、Local Runtime UI、隔离 fixtures 与 Gate 0–4 full integration 均通过。完整回归在用户明确授权下暂时启动/停止默认 service，最终 CLI/receipt/binary identity 不变且 service 恢复为 `unregistered`。

## R10. 查看与管理本地 Apple Container 资源

状态：`Verified`

作为用户，我可以查看和管理 local containers、images、volumes、networks、registries 和 system service。

验收：

- Containers：list/detail/logs/stats/inspect/run/start/stop/kill/delete。
- Images：list/pull/build/inspect/tag/push/delete/prune。
- System：status/start/stop；start 禁止 silent kernel install，执行前验证 vminit/kernel readiness。
- Volumes/Networks：list/create/inspect/delete/prune、dependency/affected-count/data-loss impact；不发明 force flag，built-in/in-use/drift 默认阻断。
- Registries：list/login/logout、endpoint/account/credential identity；secret 只经一次性 typed stdin 交给 Apple CLI Keychain owner，不进入 Capsule Vault 或持久化。
- Authenticated image push/pull 只允许受控 `capsule-g7-*` loopback endpoint/reference；external production registry 与未分类目标 fail closed。
- Dashboard 聚合 CLI/service/capability 与各资源域的 current/last-known/partial/unknown truth，不持久化第二套 runtime database。
- Local Runtime History 只保存 bounded typed action、redacted target、time、outcome；Diagnostics 只导出 privacy-safe summary；typed presets 不接受 arbitrary argv/stdin/secret。
- keyboard/menu commands、accessibility identifiers 与受约束 Finder/Terminal handoff 有静态及 packaged UI 验证。
- mutation preview 与 execution 共享 typed command；destructive action 展示影响对象。
- UI 数据可与 Apple `container` CLI truth 对账。

实现证据：Apple CLI 1.0.0/1.1.0/current-source matrix、metadata v1→v2 staged migration、controlled volume/network/registry/authenticated loopback integration、临时 Keychain default/search-list 恢复、full integration/benchmark/release matrix 与 packaged UI parity 全部通过；见 `docs/qa/gate7-local-resources-macos-polish-evidence.md`。

## R11. Capsule 身份与数据边界

状态：`Implemented`

- package、module、target、bundle、executable、环境变量和 Application Support 目录使用 Capsule 身份。
- Capsule 只识别 `CAPSULE_*` 与 `Application Support/Capsule`。
- 不自动读取或迁移身份切换前的数据、环境变量或 Vault。

## R12. Precision Workbench 原生 UI/UX

状态：`Verified`

作为用户，我可以在一致、响应式、可本地化且可访问的原生 macOS 工作台中完成所有已验证的远端与本地工作流。

验收：

- 核心 visible controls 使用 semantic token 与 Capsule-owned appearance；System/Light/Dark、High Contrast 与 Terminal theme 保持同源。
- English/简体中文可即时切换；静态文案来自 String Catalog，raw command/path/Host/resource identity 不翻译。
- 760/960/1180/1440 宽度与 480/600/650/760 短窗无窗口级 overflow、不可达 persistent action 或无出口 overlay。
- loading、empty、filter-empty、fresh、stale、Last-Known、partial、unsupported、permission denied、failure、drift、executed-unconfirmed 与 outcome-unknown 不混写。
- overlay 具备 scrim、close/Escape、focus/background isolation；关键 keyboard、stable identifier、Reduced Motion 与 200% text 有直接证据。
- Gate 0–7 的 immutable request、typed error、runtime truth、secret owner、Audit/redaction、timeout/cancellation、cleanup 与四条执行边界不回归。

实现证据：八个有序 child 的独立 evidence 与 `docs/qa/gate8-integration-release-evidence.md`。

## 共同错误与安全合同

所有 operation 必须满足：

- 明确输入、目标 Host/resource 和 trust boundary。
- 明确 timeout、cancellation、成功条件和 post-action refresh。
- 失败不改变为 success，不用空数据冒充正常。
- secret redaction 在数据 owner 层完成，不依赖每个 view 自行处理。
- destructive operation 提供 impact confirmation。
- 用户自由命令、Remote Docker typed action 和 Local Apple Container typed action 不通过同一个无约束字符串接口执行。
