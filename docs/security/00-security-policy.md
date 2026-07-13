# Capsule 安全与隐私策略

状态：Gate 0–8 Verified
最后更新：2026-07-13

## 核心原则

- 默认本地处理，不上传 Host、IP、username、路径、命令输出、probe output 或 credential material。
- 失败显式暴露，禁止 silent fallback、mock success 和无证据 optimistic state。
- Secret 的 owner 必须统一 redaction，不能依赖每个 view 自行清理。
- Remote Command、Interactive SSH Terminal、Remote Docker/Compose 与 Local Runtime 是不同 execution/trust boundary，不能混用权限或错误模型。
- Destructive action 必须在执行前展示对象、命令或影响范围。
- Apple `container` 安装/更新必须验证来源、显示版本与影响并由用户确认，禁止静默自动更新。

## Capsule 身份与旧数据

- Capsule 只读取 `CAPSULE_*`、`Application Support/Capsule` 和 `capsule-vault`。
- 不探测身份切换前的路径、变量或 Vault，不提供兼容 fallback。
- Capsule 不删除旧数据；旧数据导入若未来需要，必须是用户显式触发、可预览、可回滚的独立流程。

## Encrypted Credential Vault

当前 SSH password、private key 和可选保存的 passphrase 只能进入 Capsule Encrypted Credential Vault。

强制要求：

- 独立 master password；不得持久化 master password、等价 token 或可复用 derived key。
- App 重启后 locked；不使用 Apple Keychain 自动解锁。
- Argon2id、每 Vault random salt、authenticated encryption、random nonce 和 versioned parameters。
- Owner-only `0700` directory / `0600` file permission、atomic write、authentication/corruption detection。
- wrong password、locked、damaged、missing credential 分别失败。
- secret 只在 authentication 所需最短生命周期存在；Lock Now 后旧引用不可继续认证。
- UI、debug log、Audit、crash report、fixture 和默认 export 不含 secret。
- Change Master Password 失败必须保持原 Vault 可解锁。
- 默认 metadata backup 不含 password、private key、passphrase、master password、derived key 或 Vault ciphertext。
- Encrypted Vault backup 是独立显式 artifact；restore 必须在 Argon2 前校验 KDF 范围，并校验 checksum/authenticated metadata、master password、payload version、reference UUID 与 credential kind，失败保持当前 bytes/in-memory state，成功后 locked。

## SSH Authentication 与 Known Host

- 必须真实支持 password、OpenSSH Ed25519 key、protected OpenSSH Ed25519 key。
- 三条路径共享 trust、timeout、cancellation、redaction 和 Audit 合同。
- Private key/passphrase 不写临时明文文件。
- 首次 key 显示 fingerprint；reject 中止；changed key 默认阻断。
- `ssh-agent` 不能作为必需路径缺失时的 fallback。

## Remote Probe

- 只运行编译时 allowlisted read-only command。
- 每次执行有 timeout、output bound、parser、captured fields 和 retention rule。
- 不采集 home、environment、process arguments 等未声明敏感内容。
- parse failure 显示 unknown；raw output 不持久化或上传。
- success requires explicit remote exit `0`; stderr、non-zero exit、missing exit status 和 oversized output 均 fail closed。
- scene inactive、Vault lock、Host delete、restore 或 model shutdown 必须取消 queued/running probe 并关闭 transport/session。
- start/success/failure 写 Audit。

## Remote Command 与 Command Snippet

状态：`Implemented / Verified`

一次性 Remote Command 与 Command Snippet 当前执行合同：

- Host、渲染后 command、operation summary、risk 和 environment restriction。
- preview 与实际发送内容同源。
- timeout、cancellation、concurrency。
- stdout/stderr/exit status、output bound 和 retention。
- redaction 与 Audit fields。
- high-risk confirmation 和 environment restriction。
- command `1...16 KiB`、timeout `1...900` 秒（默认 120）、stdout/stderr 各默认 1 MiB、combined 默认 2 MiB。
- secret variable 禁止 default/persistence；renderer 同时产生 actual 与 redacted display command，UI 只展示后者。
- one-time private-key passphrase 必须在创建 async task 前复制到 immutable handoff，并同步清空 UI field；trust state 不保留 secret，需要时再次显式询问。
- request/result 不进入 metadata；Audit 只保存 request/snippet UUID、risk、environment、policy、exit/failure code 和 duration。
- start Audit 失败阻止执行；terminal Audit 失败保留远端结果并显式告警。
- cancellation 等待 child session、transport 与终态 Audit；Host edit/delete、Vault lock、restore 和 shutdown 不允许迟到写入。

禁止把自由文本命令当成 typed Docker action 绕过资源影响预览；禁止默认批量 Host mutation。

## Interactive SSH Terminal

状态：`Verified`

- PTY session 必须绑定可见 Host identity，关闭窗口必须终止或明确保留 session。
- paste 多行或包含控制字符时提供安全提示；不得自动执行剪贴板内容。
- terminal stream 设置 backpressure/内存边界，不默认写入 Audit 或 Command History 原文。
- trust、credential、disconnect、remote exit 和 local cancel 分别报告。
- 不在 terminal transcript 中做不可靠的 secret 猜测后宣称已安全记录；默认不持久化 transcript。
- remote terminal output 是不可信输入，禁止触发本地 clipboard、navigation、notification、file/shared-memory read、process 或 network side effect。
- Approved emulator 必须离线、固定版本/checksum/license，并运行于拒绝 navigation/network/logging 的 locked-down WebKit boundary；见 Accepted `docs/adr/0002-offline-terminal-emulation.md`。
- paste 必须在 emulator 默认处理前进入 native confirmation policy；确认后 exact bytes 且不得自动追加 Enter。
- keepalive 不能通过写 shell 字节或隐藏 exec 模拟；失败与普通 network disconnect 分开建模，无法真实验证的 transport limitation 必须显式记录。

## Remote Docker 与 Compose

状态：Gate 3 Read `Verified`；Gate 4 Mutation `Verified`

- 通过已验证的 Host SSH transport 执行，不默认暴露或连接 Docker TCP API。
- capability detection 分开报告 binary missing、daemon unavailable、permission denied、Engine/Compose version unsupported。
- UI 只能触发 adapter 生成的 typed Docker/Compose action，不能自行拼接 shell string。
- 每次 action 必须携带 Host ID 和 resource identity，避免跨 Host 误操作。
- image mutation identity 包含 exact repository reference；同 digest aliases 不合并为一个 destructive target，remove 发送并验证所确认的 `repository:tag`。
- 每个 sampled result/resource 携带 `sampledAt` 与 capability schema/version；UI 始终显示当前 Host identity。
- 只读 snapshot 仅保存在内存，failure 保留 Last-Known 但显式标记 stale/error；空成功不能冒充 failure，failure 不能冒充空成功。
- 所有 read 都有 timeout、cancellation、output bound 与 tracked-resource cleanup；failure taxonomy 区分 Docker domain 与 SSH trust/credential/transport outcome。
- mutation preview、confirmation 与执行绑定同一 immutable typed request/impact；发送前重新验证 Host/credential/known-host/capability/target/dependencies/config/rendered command，drift 必须阻止。
- mutation 后禁止 optimistic cache write；重新查询 CLI truth，并分开报告 not dispatched、verified、executed but unconfirmed 与 outcome unknown。
- cancellation 不宣称 rollback；可能已 dispatch 时尝试安全 refresh。Container exec 只支持 non-interactive executable + argv；interactive 模式仍按独立 PTY/session 合同处理。
- Compose `down`、remove volumes、recreate、prune 和 force remove 必须展示 project、services、containers、networks、volumes 与数据丢失风险。
- elevated mutation review 必须同时确认 exact Host/target/impact/plan 与不可逆或数据丢失警告；复核层打开时背景资源表和 Inspector 不得继续接收输入或暴露到辅助功能导航。
- 禁止自动安装 Docker/Compose、修改 socket permission、加入 `docker` group 或使用 `sudo` fallback。

## Local Runtime ProcessRunner

状态：Gate 5–7 `Verified`

- 使用固定 executable + argv，不通过 `/bin/sh -c` 拼接用户输入。
- 明确可传递的 environment allowlist；默认不继承无关 secret-bearing variables。
- stdout/stderr 有大小上限或 streaming backpressure。
- timeout/cancellation 必须终止子进程并报告真实 termination status。
- preview 与 execution 来自同一个 typed command model。
- Local Runtime History 只保存 typed action、redacted target、time 与 five-outcome result；不保存 argv、stdin、stdout/stderr、inspect JSON、registry password/token 或 secret-looking env value。
- 普通 `LocalProcessRunner` 继续禁止 stdin。Registry login 仅使用固定 typed one-shot secret-input runner；bytes 只写 child stdin，随后关闭并清零本地 buffer。
- unavailable capability 在执行前阻止，不以 command-not-found 作为正常 capability detection。

## Apple container 安装与版本更新

状态：`Verified`

- 更新信息、下载和安装机制只能来自实现时重新核对的 Apple 官方来源；第三方镜像或非官方脚本不能作为 silent fallback。
- 更新前展示 current/target version、来源、权限、service interruption、running containers 和可能不可逆的格式/兼容影响。
- 禁止后台静默安装、更新或降级；用户必须对具体版本计划明确确认。
- 下载产物的真实性/完整性校验按官方分发机制执行；无法验证时必须阻止执行并说明原因。
- 若需要 privilege escalation，必须单独设计最小权限流程，不持久化管理员密码，不把密码传入 argv/history/logs。
- Gate 5 不使用 `sudo`、`/usr/sbin/installer`、Authorization Services helper 或 Apple `update-container.sh`；只通过 `/usr/bin/open -a /System/Library/CoreServices/Installer.app <signed.pkg>` 交给系统可见授权 UI。
- release metadata、signed asset 名称/URL/大小/SHA-256、package signature、binary/receipt/tool identity 与 plan expiry 分别校验；任何 mirror、unsigned fallback 或 drift 都阻断。
- installer/command exit success 不是最终成功条件；必须重新验证 binary version、service status 和关键 CLI smoke path。
- Installer handoff 后最多轮询五分钟；CLI/receipt 不一致为 partial，smoke 未确认或超时为 unconfirmed/unknown，取消不声称 rollback。
- partial update、service restart failure 和 resource unavailable 必须保留真实错误及恢复建议；无官方可靠机制时不承诺自动 rollback。

## Destructive Impact

delete、prune、kill、Compose down、system stop 和 runtime update 等操作至少展示：

- object type、name、id、current state。
- affected count 和 dependencies。
- in-use/running 状态。
- reclaimable space（CLI 可可靠提供时）。
- force flag、不可逆性和恢复方式。
- 对 update 额外展示 current/target version、service interruption 和 running resource 影响。

确认后实际对象集合变化时必须重新提示或失败，不能使用过期 impact 静默执行。

## Registry 与文件边界

状态：Gate 7 credential contract `Verified`

- Registry secret 不进入 argv preview、history、logs、diagnostics 或 analytics。
- Registry list 只读取 endpoint/account/timestamp metadata，不读取、枚举、导入或保存现有 secret。
- Apple CLI Keychain domain `com.apple.container.registry` 是 registry secret 的唯一 owner；Capsule Vault 只负责 SSH credential，禁止复制或 silent fallback。
- Login argv 固定使用 `--password-stdin`；secret 不进入 argv、environment、preview、Audit、History、logs、Diagnostics、fixtures、metadata、backup 或 Git diff。
- Logout 在 dispatch 前要求 normalized endpoint/account identity 精确匹配，即使官方 CLI 最终按 endpoint 删除。
- Authenticated push/pull 只允许随机 `capsule-g7-*` loopback endpoint 和 exact `endpoint/runID/` reference boundary；外部 production registry push 禁止。
- 受控集成仅在保存并可恢复 default/search-list 时短暂切换独立临时 Keychain；不读取既有 entry，cleanup failure 直接阻断 Verified。
- Host mount 与 copy file 必须验证本地路径、授权、symlink 和目标覆盖。
- SFTP overwrite 必须让用户选择 skip、overwrite、rename 或明确的 newer policy。

## Audit 与 Command History

- Audit 面向安全和用户操作追溯；Command History 面向本地 CLI 调试，两者不能默认记录同一敏感 payload。
- 当前 Audit 覆盖 Vault、Credential、Host、connection、trust、probe、Last-Known、Command Snippet CRUD、Remote Command、Interactive Terminal，以及 Remote Docker read/mutation prepared/confirmed/blocked/start/terminal outcome。
- Docker mutation Audit 只保存 allowlisted request/Host/action/count/flag/result code，不保存 raw output、exec argv、Compose config、path、secret 或完整资源 payload。
- 当前 Audit 已覆盖 local runtime mutation prepared/confirmed/blocked/started/terminal outcome 与 runtime update；只保存 allowlisted non-secret identity/count/result code，不保存 command output、build context payload 或 registry secret。
- Local Runtime History 是独立 metadata collection，默认上限 200、允许 1...1000，支持 filter、clear 与显式 redacted export；retention 更新与裁剪同一原子事务完成。
- Diagnostics 先显示 sections/excluded categories preview，只导出 CLI/capability/service 与资源域汇总、redacted History；默认排除 Host/IP/username/path/secret/raw command/output/inspect payload，失败不留下部分文件。

## 隐私与遥测

任何遥测必须先定义 opt-in、event schema、forbidden fields、retention、identity、export/delete 和关闭行为。

默认禁止上传：hostname、IP、username、local/remote path、command/output、inspect JSON、environment、registry credential、SSH credential、raw probe 或 diagnostics bundle。

## Gate 8 presentation security

状态：`Verified`

- Redesign 只改变 presentation；View 不获得 credential、registry secret、raw Vault payload、shell rendering、local argv rendering 或 persistence write ownership。
- Remote command preview、Docker/Compose impact、Local Runtime plan 与实际执行仍绑定同一 immutable typed request；主题、语言、breakpoint 或 inspector 切换不能重建或修改 request。
- Shared modal scrim 与 feature modal background isolation 阻止 review 打开时底层资源表/inspector 接收 hit testing；关键 destructive flow 同时从 accessibility subtree 隐藏背景并保留 Cancel/Escape。
- System/Light/Dark、English/简体中文与 200% text projection 不持久化 runtime truth，不将 raw command/output/path/Host identity 送入本地化字符串。
- Gate 8 未新增 dependency、metadata schema、remote agent、Docker TCP/sudo fallback、Keychain/Vault fallback 或 production mutation path。

完整回归与残余风险：`docs/qa/gate8-integration-release-evidence.md`。
