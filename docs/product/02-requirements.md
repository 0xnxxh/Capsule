# Capsule 需求规格

状态：Active
最后更新：2026-07-19
职责：定义当前公开行为和可验证验收标准。

## 状态规则

本文件所有需求当前为 `Verified`，除非小节明确标记 `Planned`。实现状态不能替代 [QA 验证矩阵](../qa/00-verification.md)。

## R1 Host 与凭据

用户可以创建、编辑、选择和删除 Host，并使用 password、OpenSSH Ed25519 private key 或 protected private key authentication。

验收：

- Metadata 只保存 Host 和 Credential Reference，不保存 secret。
- Host/credential 变更使用 validation + atomic replacement；失败保持原磁盘和内存状态。
- Vault 重启后 locked；wrong password、damaged envelope、missing credential 和 unsupported key 显式失败。
- Host delete、credential delete、restore 和 Vault lock 清理依赖中的 pending/running operation。

## R2 Trust、Probe 与 Last-Known

用户可以确认首次 host key、阻断 changed key，并查看 Host 的 current 或 Last-Known 健康状态。

验收：

- Remote Probe 只使用固定只读命令，提供 latency、CPU、memory、root disk、uptime、`sampledAt` 和字段级错误。
- Unknown/changed host key 不得静默接受。
- 10 分钟以上 snapshot 不能显示为实时；刷新失败保留旧 snapshot 时必须显示 failure 和采样时间。
- Active scene + unlocked Vault 才允许 background refresh；取消后等待 owned operation cleanup。

## R3 Remote Command 与 Snippet

用户可以向一个 Host 发送一次性命令，或从带 typed variables、risk、environment 和 timeout 的 Command Snippet 生成命令。

验收：

- Preview 与 actual request 来自同一 immutable model。
- Start Audit 失败阻止 SSH dispatch；terminal Audit 失败不覆盖真实远端 outcome。
- stdout、stderr、exit status、duration、timeout、cancellation、output limit 和 transport failure 分离。
- Secret variable 无 persisted default，不进入 metadata、backup、Audit 或结果。
- 结果发布后 tracked transport/channel/activity 为零。
- Review 展示 exact request、target 与风险；最终执行按钮直接生成 Core confirmation，高风险只改变语义与危险样式，不增加通用勾选项。

## R4 Interactive SSH Terminal

用户可以打开一个 Host 的单前台交互式 SSH PTY。

验收：

- Exec 与 PTY 使用独立 service/lifecycle。
- 支持 resize、keepalive、paste confirmation、disconnect、explicit reconnect 和 system Terminal handoff。
- Trust/passphrase resume 保留同一 immutable request；reconnect 创建新 request。
- Terminal byte stream、input 和 transcript 不持久化；pending bytes 和 scrollback 有界并显示 truncation。
- Offline emulator 不产生 navigation、network、clipboard、notification、process 或 log side effect。

## R5 Remote Docker/Compose Read

用户可以通过 Host SSH transport 查看远端 Docker images、containers、stats、logs、ports、inspect 和 Compose projects。

验收：

- Binary、daemon access、Engine version、Compose version 和 required capability 分别探测。
- 每个 request/resource/snapshot 绑定 Host、CLI identity/version 和 `sampledAt`。
- Missing、permission denied、daemon stopped、unsupported version/output、parser failure 和 SSH failure 分离。
- Snapshot 只存在于 runtime；失败时可保留 Last-Known，但不得 optimistic mutation。
- UI 不拼接 Docker command，不要求 Docker TCP API，不自动修改权限。

## R6 Remote Docker/Compose Mutation

用户可以执行 typed container/image/Compose action。

验收：

- Container：start、stop、restart、kill、remove、non-interactive exec。
- Image：pull、tag、remove、prune。
- Compose：pull、up、down、start、stop、restart、logs。
- Plan/confirmation 绑定 Host、resource/project identity、capability 和 baseline truth。
- Destructive action 展示对象、依赖、force/volume/recreate 等影响；confirmation 后重新检查 drift。
- Standard/elevated review 由一次最终按钮确认；`irreversible || dataLossRisk` 时额外要求精确 target identity proof。
- 缺少 protected-key passphrase 时先进入唯一 passphrase sheet，再发布 preparing/executing；恢复后继续原 intent/plan，不叠加活动遮罩。
- Dispatch 后刷新真实 CLI truth；结果显式区分 not-dispatched、verified、unconfirmed、partial 和 unknown。

## R7 Apple container Discovery 与 Version

用户可以查看本机 Apple `container` 的支持状态、CLI/service/version/capability，并对官方 install/update 计划进行确认。

验收：

- Missing、unsupported、outdated、current、unknown 和 service stopped 分离。
- External release metadata 必须通过 allowlisted official source、asset name、size、digest 和 signature/installer checks。
- Plan 包含 current/target version、来源、权限、service interruption、running-resource impact 和 post-checks。
- Update review 将 preview、interruption 和 Installer authorization 合并为最终危险按钮的一次显式确认，Core 仍验证三个 confirmation 字段。
- Capsule 不收集管理员密码，不运行 hidden sudo，不把 Installer handoff 当作完成。
- Update 后以 bounded polling 重新确认 binary/version/service truth。

## R8 Local Runtime Resources

用户可以查看和操作 Apple `container` system、containers、images、volumes、networks 和 registries。

验收：

- 所有 process request 使用 absolute executable URL、argv、allowlisted environment、bounded output/timeout；禁止 shell launcher。
- Read snapshot 携带 CLI/capability identity、`sampledAt`、availability 和 partial/stale issue。
- Refreshing 保留上一份 inventory/discovery、选择、过滤和 inspector；局部 indicator 显示进行中，mutation 在替换完成前禁用。
- Mutation 使用 immutable plan/impact/confirmation、两阶段 drift 和 post-action truth。
- Streaming action 有 bounded admission、consumer acknowledgement、sticky truncation、timeout/cancel 和 exactly-once cleanup；App presentation 以 75ms cadence 合并 chunk，终态 flush 一次，取消后拒绝迟到发布。
- In-use/builtin/dependency/registry policy 在 dispatch 前 fail closed。

## R9 Registry Secret、History 与 Diagnostics

用户可以使用一次性 secret 登录 Apple registry、按精确 identity logout，并查看 privacy-safe History/Diagnostics。

验收：

- Apple CLI Keychain 是 registry secret 的唯一 owner。
- Secret 只进入专用 typed child stdin；不进入 argv、environment、preview、result、error、Audit、History、Diagnostics、metadata 或 fixture evidence。
- Generic `LocalProcessRunner` 保持 stdin-free。
- History 只保存 typed action、redacted target、时间和 outcome。
- Diagnostics 排除 Host/IP/username/path/secret/raw command/raw output/inspect payload。

## R10 Native Workbench

用户可以在支持的窗口尺寸、主题和语言下使用一致的原生工作台。

验收：

- Application Sidebar 支持 persisted expand/collapse；窄窗口使用固定 icon rail + labeled overlay。
- Host/Local Runtime context navigation 在宽屏 dock、窄屏 drawer；runtime truth 仍由 service/Core owner 提供，App presentation 分属 Workspace/Host/Security/Command/Terminal/Docker/Local Runtime/Streaming owner，`AppModel` 只保留动作 façade 与兼容转发。
- 共享 control/surface 覆盖 field、search、select、toggle、status、failure、modal、table 和 destructive review。
- Sheet 保持设计宽度并允许垂直 resize；长内容可滚动；sheet 继承 active Locale。
- 支持 System/Light/Dark、English/简体中文、keyboard/VoiceOver 关键路径、Reduced Motion 和 200% text。
- UI 不显示 mock success，不用颜色作为唯一状态信号，不隐藏 target、sample time、failure 或 destructive impact。
- Recoverable feature failure 使用非阻塞 notice；只有 Trust/passphrase、最终 review、startup/security fatal state 可以阻塞背景，且同一时刻只展示一个阻塞层。
- `CAPSULE_PERF_DIAGNOSTICS=1` 仅记录固定 body/interaction 名；默认关闭，不记录 target、command、path、secret 或 output。

## R11 应用更新与分发

用户可以从应用菜单检查并安装经过签名验证的 GitHub Release 更新。

验收：

- 应用菜单提供 English/简体中文的 `Check for Updates…` 入口，由应用生命周期持有的 Sparkle controller 执行。
- Feed 固定为 `https://github.com/0xnxxh/Capsule/releases/latest/download/appcast.xml`，不接受用户输入或运行时重定向。
- 每个 release 提供匹配版本的 `Capsule-v<version>.dmg` 与 `appcast.xml`，appcast 包含 Sparkle EdDSA signature。
- Sparkle private key 不进入 Git、app bundle、日志或 release asset；应用只嵌入匹配公钥。
- 当前 ad-hoc 签名且未 notarize 的产物在 README 明示 Gatekeeper 安装步骤，不表述为 Developer ID/notarized build。
