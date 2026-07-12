# 决策日志

状态：MVP-0 through Gate 3 Decisions Accepted
最后更新：2026-07-11

## 使用规则

这里记录尚未升级为 ADR 的工程决策。

格式：

```md
## D-YYYYMMDD-短标题

状态：Proposed / Accepted / Superseded

背景：
- ...

选择：
- ...

影响：
- ...

升级 ADR 条件：
- ...
```

## D-20260708-direct-download-first

状态：Accepted

背景：

- Capsule 的 MVP-0 需要 SSH、known_hosts、应用自有 Encrypted Credential Vault 和本地文件访问等能力；不使用 Apple Keychain。
- Mac App Store 沙盒会影响这些能力，需要单独验证。

选择：

- MVP-0 以官网直接下载版本为目标。
- Mac App Store 不作为 MVP-0 发布阻塞项。
- App Store 能力差异后续用 distribution capability matrix 管理。

影响：

- MVP-0 可以先验证核心本地工作台价值。
- App Store 版本的功能降级、授权流程和文案不能临时补，需要单独 gate。

升级 ADR 条件：

- 创建实际分发流水线。
- 决定是否支持 App Store 版本。

## D-20260710-encrypted-credential-vault

状态：Accepted

背景：

- Capsule 必须支持 password、private key 和 passphrase-protected private key authentication。
- 产品明确禁止使用 Apple Keychain。
- Secret 不能进入 Host metadata、日志、Audit Record 或默认同步路径。

选择：

- Capsule 使用应用自有的本地 Encrypted Credential Vault。
- Vault 由用户 master password 解锁；master password 不持久化，app 重启后必须重新解锁。
- Credential Reference 只保存 Vault entry id 和非秘密展示信息。
- Password、private key 和用户明确选择保存的 passphrase 可以进入 Vault。
- 密码学实现必须采用成熟库、memory-hard KDF 和 authenticated encryption；具体库、算法、参数与迁移格式由 ADR 决定。
- `ssh-agent` 不属于 MVP-0 必需认证路径，也不能替代 password、private key 或 private key + passphrase。

影响：

- 首次使用需要创建 Vault master password，之后每次 app 启动需要解锁。
- Capsule 无法通过系统凭据恢复 master password，UI 必须提前说明不可恢复风险。
- Vault 格式、加密库、迁移、备份和损坏恢复成为发布前安全门禁。

升级 ADR 条件：

- 已满足；本决策同步固化为 `docs/adr/0001-encrypted-credential-vault.md`。

## D-20260710-ssh-runtime-and-bounds

状态：Accepted

背景：

- Citadel 0.12.1 的高层连接接口不能在握手阶段由调用方可靠地及时取消。
- 直接把已有 TCP channel 交给 Citadel 的公开接口会在非 EventLoop 上同步修改 NIO pipeline，触发前置条件失败。

选择：

- 保留 Citadel 的 OpenSSH Ed25519 私钥解析和认证 delegate。
- 连接、NIOSSH pipeline、session channel、静态 probe 和输出上限由 Capsule 直接管理。
- timeout/cancellation 使用 Capsule 自有的 exactly-once race coordinator；先返回确定错误并关闭 channel，不等待第三方 future 退栈。
- Probe command 固定编译在二进制内，响应上限 16 KiB；不接受用户 command 输入。

影响：

- 黑洞握手的 1 秒 timeout 和主动 cancellation 均能在 3 秒门槛内返回。
- SSH 层需要持续用受控 OpenSSH host 回归三种认证、Known Host 和 probe。
- MVP-0 私钥格式仍只保证 OpenSSH Ed25519，其他格式显式失败。

升级 ADR 条件：

- 增加其他密钥算法、jump host、port forwarding 或可编辑远程命令时。

## D-20260708-mvp0-safe-host-visibility

状态：Accepted

背景：

- 原 P0 同时覆盖 Host CRUD、SSH、Known Host Verification、Status、Docker、SFTP、Command Snippets、Terminal、Audit 和本地存储，作为单批次风险过高。

选择：

- MVP-0 收敛为 Safe Host Visibility。
- Docker、SFTP、Command Snippets、Terminal depth 后置到 feature gates。

影响：

- 首次开发闭环更小。
- 每个远程动作类型可以先补足安全、设计、工程和 QA 证据再实现。

升级 ADR 条件：

- 代码里出现 feature flag、模块拆分或发布通道绑定。

## D-20260710-capsule-identity-cutover

状态：Accepted

背景：

- 仓库目录和产品名称已经切换为 Capsule，但代码、target、bundle、环境变量、持久化路径和文档仍使用旧身份。
- 旧数据兼容会要求保留旧路径、旧环境变量和旧 Vault authenticated metadata domain。

选择：

- package、module、target、type、bundle、executable、environment 和测试 identity 全部切换为 Capsule。
- 默认数据目录使用 `Application Support/Capsule`，override 使用 `CAPSULE_DATA_DIR`，Vault domain 使用 `capsule-vault`。
- 不读取、不复制、不解密身份切换前的数据，不提供 legacy fallback。

影响：

- 旧 metadata 和 Vault 留在原位置，但 Capsule 不可见。
- 这是显式 breaking change；未来若需要导入，只能作为用户触发、可审计的独立工具设计，不能恢复 silent fallback。

升级 ADR 条件：

- 决定提供任何旧数据 import/export 或跨版本 Vault migration。

## D-20260710-three-workspace-product-boundary

状态：Accepted

背景：

- 当前代码已经实现远端 SSH Host visibility。
- 用户目标还包括 Remote Command、Interactive SSH Terminal、远端 Docker/Compose 和本机 Apple `container` control center。
- `docs/capsule-docs/` 的早期“remote management/Compose 非目标”与当前目标冲突。
- Remote Host、Remote Docker/Compose 与 Local Apple Container 拥有不同 trust boundary、状态来源和 mutation 风险。

选择：

- Capsule 定义为服务器与容器工作台，包含 Remote Server、Remote Docker/Compose 和 Local Apple Container 三个显式模块边界。
- Remote Command、Command Snippets 和 Interactive SSH Terminal 是 Remote Server 的核心操作面，不再作为 Apple `container` 之后的附属 backlog。
- Remote Docker/Compose 通过选定 Host 的 SSH transport 工作，不默认使用 Docker TCP API。
- 本机 Apple `container` 使用 local process runner；两类容器运行时不共享 adapter 或 resource domain model。

影响：

- 当前 SSH 基座继续作为已实现能力，不被来源资料中的“remote management 非目标”删除。
- Compose Project 管理进入正式产品路线，不再列为非目标。
- 三个工作台复用三栏信息架构与安全交互原则，但 execution、truth、credential 和 resource model 独立设计。

升级 ADR 条件：

- Remote Command、PTY、Remote Docker adapter、Apple `container` adapter 或跨 workspace navigation 进入实现。

## D-20260710-apple-container-version-management

状态：Accepted

背景：

- 用户要求 Capsule 不仅管理 Apple `container` 资源，还要支持管理和更新 Apple `container` 版本。
- 早期资料只计划显示 CLI version，并明确把 Apple `container` 自身 update 排除在 MVP 外。
- 安装与更新涉及外部来源、权限、service interruption、running resources 和 partial failure，不能等同于普通 CLI mutation。

选择：

- Apple `container` version management 进入正式 Local Runtime 产品范围。
- Discovery 必须区分 missing、unsupported、outdated、current 和 unknown。
- 安装/更新只使用进入开发时重新核对的 Apple 官方来源与官方机制，不在当前文档假定固定 package manager 或 command。
- 执行前生成 `RuntimeUpdatePlan`，展示 current/target version、来源、权限、service/container 影响和 post-update validation。
- 禁止 silent auto-update；必须由用户明确确认。只有官方机制可可靠支持时才提供 downgrade/rollback。

影响：

- Version manager 与普通 `AppleContainerAdapter` mutation 分离，拥有更高安全和 QA 门禁。
- 更新后不能仅凭 installer exit status 宣告成功，必须重新验证 version、service status 和关键 CLI smoke path。
- 自动检查策略、下载校验、权限提升方式和失败恢复在实现前需要进一步 decision/ADR。

升级 ADR 条件：

- 确定实际安装渠道、签名/校验机制、privileged helper、自动检查周期或 rollback 策略。

## D-20260710-apple-container-integration-fixture

状态：Accepted

背景：

- SSH integration 需要可重复的 Linux OpenSSH host 与 TCP blackhole。
- Capsule 后续产品方向是 Apple `container`，不应让验证流水线依赖 OrbStack 或 Docker daemon。

选择：

- `scripts/test-integration.sh` 使用本机已验证的 Apple `container` CLI 1.1.0 command surface：`system status/start/stop`、`build`、`run`、`logs`、`delete`、`image delete`。
- 首次启动显式使用 `--enable-kernel-install --timeout 120`，避免自动化流程等待交互式 kernel 选择。
- 测试镜像定义使用 `Containerfile`，bind mount 使用显式 `--mount type=bind,...,readonly`。
- 脚本只清理带 Capsule 前缀且包含当前 process id 的唯一测试资源；仅当脚本自己启动 service 时才停止它。

影响：

- 真实 SSH 集成与后续 Local Runtime 产品方向一致，并提供第一条 Apple `container` process-level 证据。
- 测试环境要求 Apple silicon、受支持 macOS 和已安装 Apple `container`；缺失时显式失败。
- 当前脚本仍是专用 fixture orchestration，不提前抽象为 UI runtime adapter。

升级 ADR 条件：

- 该脚本的 command runner 或 capability detection 被产品代码复用。

## D-20260712-apple-container-signed-installer-handoff

状态：Accepted

背景：

- Apple 1.1.0 通过 GitHub Releases 分发 signed `.pkg` 与 SHA-256 digest。
- Apple `update-container.sh` 可交互回退 unsigned package，且不校验 release digest。
- Gate 5 不允许 Capsule 捕获管理员密码、运行 `sudo`、静默安装或把 Installer handoff 当成功。

选择：

- Capsule 只接受 `api.github.com/repos/apple/container/releases/latest`、精确 release/tag/download 路径、stable signed asset、bounded size 与 GitHub digest。
- 下载到 `0700` run directory / `0600` file，流式校验 SHA-256，再由 typed `pkgutil --check-signature` 验证 Apple Containerization signer。
- 通过 `/usr/bin/open -a Installer.app` 展示系统 Installer；执行前服务必须由用户显式停止。
- handoff 后 bounded polling CLI、receipt、service 与 smoke；结果区分 verified、partial、executed-unconfirmed、unknown。

影响：

- 不提供 unsigned/mirror fallback、silent auto-update、downgrade 或 rollback。
- AppModel 的 discovery/plan/outcome 状态独立，确认无效时不写 confirmed Audit。
- 现有 Gate 0–4 full integration 会启动默认 service。Apple `SystemStart` 即使使用自定义 roots 仍硬编码默认 launchd label/Mach service，因此 custom roots 不能作为隔离证明。最终回归在用户明确授权覆盖该约束后执行；全部 lanes 通过，run-scoped fixtures 被清理，CLI/receipt/binary identity 未变化，service 恢复为原始 `unregistered`，Gate 5 据此标记 Verified。

升级 ADR 条件：

- 引入 privileged helper、后台 update policy、notarized distribution 或官方可隔离 service identity 时。

## D-20260710-gate1-immutable-bounded-remote-command

状态：Accepted

背景：

- Gate 1 需要一次性用户命令，但不能引入无边界 stream、第二套 SSH trust/credential 逻辑、silent sudo 或持久化 secret/command output。
- Preview 后重建 Host、command 或 policy 会产生“用户确认的内容”和“实际发送内容”漂移。

选择：

- Preview、confirmation、trust/passphrase resume 与 SSH exec 共享同一个非 `Codable` immutable `RemoteCommandExecutionRequest`。
- Probe 与 command 共用 `SSHConnectionRuntime` 的 validation/auth/trust/connect/error mapping；command 单独拥有 bounded exec handler 与结构化结果。
- Snippet placeholder 只能位于 shell quote 外；typed value 总是渲染成一个 POSIX single-quoted token。
- Start Audit 先于网络执行；terminal Audit 使用 allowlist。Cancellation 等待 SSH cleanup 与 terminal Audit 完成。
- UI 同时只运行一个前台 command；不增加 PTY、Command History、background 或 multi-Host API。
- UI one-time secret 在 async boundary 前复制为 immutable value 并同步清空 field；trust resume 保留 request ID，但不保留 passphrase。

影响：

- 用户能明确区分 non-zero、timeout、cancel、trust、auth、transport、encoding 与 output-limit。
- Secret variable 仍可能被 Swift/第三方库在进程内复制，但不会由 Capsule 持久化、记录或显示 actual value。
- Target account shell semantics 仍然生效；Gate 1 不承诺 shell sandbox。
- Packaged UI completion audit 曾发现 mutable `@State` passphrase 被异步 task 读取为空；App-layer regression、controlled SSH integration 和 packaged E2E 共同锁定修复。

升级 ADR 条件：

- 引入 Command History、multi-Host/background execution、typed Docker adapter 复用或其他 shell/quoting strategy。

## D-20260710-gate2-pty-terminal-boundary

状态：Accepted

背景：

- Gate 2 需要成熟 terminal emulation、独立 PTY lifecycle、bounded stream/scrollback 和 paste safety；不能把 Gate 1 exec channel 改造成 Terminal，也不能自研残缺 ANSI parser。
- NIOSSH/Citadel 已提供 PTY/shell/resize protocol events，但仓库没有 emulator。
- 远端 terminal output 属于不可信输入，不能触发本机 file/shared-memory read、clipboard、navigation、notification、process 或 network side effect。

选择：

- 使用独立 `SSHTerminalService` 和 immutable request/state machine，复用 `SSHConnectionRuntime` 但拥有独立 PTY child channel、byte stream、input/resize/cleanup contract。
- 采用离线 `@xterm/xterm` 6.0.0 assets，通过 locked-down `WKWebView` adapter 运行；完整取舍记录于 Accepted `docs/adr/0002-offline-terminal-emulation.md`。
- transport-to-emulator 使用 manual read + parser acknowledgement backpressure；scrollback 固定有界并显示 truncation。
- paste 在 browser capture boundary 被 native policy 拦截；危险 paste 二次确认，确认后 exact bytes/no auto Enter。
- pinned NIOSSH 没有 public generic OpenSSH keepalive request；MVP 使用 TCP keepalive + inactivity watchdog，不向 shell 写入心跳、不隐藏 exec、不自动重连。
- Terminal content 不持久化；Audit 只记录 allowlisted session summary。

影响：

- 用户已于 2026-07-11 批准 dependency/resource 变更；实现必须保持固定版本、离线资源与 checksum/license 门禁。
- WebKit 形成新边界，必须通过 CSP、navigation cancellation、message validation、offline checksum 和 no-log tests 锁定。
- TCP keepalive 不等于 server-acknowledged OpenSSH keepalive；真实 half-open fixture 能力若有限，最终 evidence 必须明确说明，禁止 mock success。

升级 ADR 条件：

- 已满足；terminal emulator 选择涉及安全、分发和跨模块接口，记录为 Accepted `ADR 0002`。

## D-20260711-gate3-remote-docker-read-contract

状态：Accepted

背景：

- Gate 3 需要通过已验证的 Host SSH transport 读取远端 Docker/Compose
  当次 CLI truth，同时保持 Remote Command、Interactive Terminal 和 typed
  Docker execution boundary 分离。
- Docker/Compose command surface 随版本变化，当前官方 reference 支持
  Docker images/ps/stats 的结构化 format，以及 Compose ls/ps/config JSON；
  仅凭版本号仍不能证明每个目标 Host 支持所需 flag。
- Gate 3 的 logs、inspect 和 Compose config 可能产生大输出，不能在每次
  主刷新中对全部资源无界采集。
- 现有 Apple `container` integration fixture 可运行独立 Linux VM。受控
  试验显示 `--virtualization` 会因不支持 nested virtualization 失败，而
  `docker:dind` 配合 `vfs` storage driver 能启动真实 Docker daemon。

选择：

- 建立独立 `RemoteDockerAdapter`，唯一拥有 typed read command rendering、
  Engine/Compose version detection、required-flag capability probes、parser 和
  capability mapping；UI 与任意 Remote Command 输入接口都不能提供 Docker
  shell string。
- Gate 3 主刷新只采集 discovery、images、all containers、one-shot stats 和
  Compose project/container summaries；logs、ports、inspect、Compose config
  使用 Host/resource-bound typed on-demand read，全部有 timeout/output bound。
- 暂定最低验证 lane 为 Docker Engine/CLI 24.0.9 + Compose 2.24.7，代表性
  新版本 lane 为 Docker 27.5.1 + Compose 2.32.4。版本号与 `--help` capability
  probe 必须同时满足；不支持时显式失败，不解析脆弱 table 输出。
- Runtime snapshot 只保存在内存；每个 request/result/resource 携带 Host ID、
  capability version 和 `sampledAt`。失败保留 last success 但标记
  Last-Known/error；cancellation 不写入迟到状态。
- Integration 使用 run-scoped `docker:<version>-dind` Apple-container Linux VM，
  `--cap-add ALL`、空 `DOCKER_TLS_CERTDIR`、`--storage-driver=vfs`，并安装校验
  Docker 官方 release 的 pinned Compose plugin；禁止 `--virtualization`。
- 不使用 Docker TCP API、sudo fallback、自动安装、chmod/socket/group 修改、
  legacy `docker-compose` fallback 或 Gate 4 mutation。

影响：

- Gate 3 可以复用 SSH auth/trust/connect/cleanup，而不复用 Remote Command
  UI/confirmation/任意字符串合同。
- 大输出变成显式用户触发且仍有界，主刷新保持可取消和可对账。
- 低于最低 lane 或缺少 required flag 的 Host 会显示 unsupported；Capsule
  不会 silent fallback 到未经验证的文本 parser。
- Fixture 会下载较大的多架构 Docker 镜像，但只创建可销毁、唯一命名的
  测试资源，不触碰个人或生产 Docker server。

升级 ADR 条件：

- 引入新依赖、Docker TCP API、持久化资源 schema、跨 workspace 通用 runner、
  legacy Compose fallback，或 Gate 4 mutation 复用后形成不可逆跨模块合同。

## D-20260711-gate4-remote-docker-mutation-contract

状态：Accepted

背景：

- Gate 4 在 Gate 3 已验证的 Host SSH transport、runtime-only CLI truth 和
  `RemoteDockerAdapter` boundary 上增加 container/image/Compose mutation。
- Docker 官方 CLI reference 定义了 container stop/restart timeout、kill signal、
  remove force/volume、exec argv；image remove/prune；Compose up/down/stop/restart/
  logs 等 flag。官方文档同时说明 image prune 默认只移除 dangling images，
  `--all` 才扩展为所有未被 container 引用的 images；Compose down 默认移除
  project containers/networks，`--volumes` 才移除声明的 named/anonymous volumes。
- 仅凭 CLI/Compose version 不能证明某个安装具有全部 required flags；同一 Host
  的 target/dependency/config 也可能在 preview 与 dispatch 之间变化。
- SSH timeout/cancellation 可能发生在远端已经收到命令之后，不能宣称 rollback。

选择：

- `RemoteDockerAdapter` 继续作为 typed mutation rendering、required `--help`
  probe、version/capability mapping 和 parser 的唯一 owner；UI、AppModel、
  coordinator/service 不持有 mutation shell string。
- Capability matrix 由版本 floor 与实际 Host `--help` 同时判定：

| Capability | Required surface | 24.0.9 / 2.24.7 | 27.5.1 / 2.32.4 |
| --- | --- | --- | --- |
| container mutations | start；stop/restart `--time`；kill `--signal`；rm `--force --volumes` | Verified | Verified |
| non-interactive exec | `CONTAINER COMMAND [ARG...]`；不发送 `-i/-t` | Verified | Verified |
| image mutations | pull；tag source/target；rm `--force --no-prune` | Verified | Verified |
| image prune | `--force` 与可选 `--all` | Verified | Verified |
| Compose mutations | pull/up/down/start/stop/restart；detach/recreate/orphan/volume/timeout flags | Verified | Verified |
| Compose logs | bounded `--tail`，不使用 `--follow` | Verified | Verified |

- UI 只创建 `RemoteDockerMutationAction`。`prepare` 重新采样 CLI truth、rebind
  identity 并生成 immutable request + impact；confirmation 绑定整个 request/impact。
  `mutate` 在 dispatch 前再次验证 Host、credential、known-host、capability、target、
  dependencies、Compose config 和最终 rendered command，任何变化返回 `stateDrift`。
- destructive impact fail closed：缺少 exact container inspect 或 Compose config 时
  不提供弱 preview。image prune default 与 `--all` 计算不同候选集；可回收字节在
  CLI 不能预先可靠提供时显示 unknown，实际 Docker reclaimed output 只作为结果。
- image list/presentation 与 remove request 绑定 exact Host + image ID + repository
  reference；同 digest 的多个 tags 是不同 UI rows。`image rm` 渲染确认过的
  `repository:tag`，postcondition 只要求该 reference 消失，不能把仍存在的 alias
  误判为目标仍在或误删整个 digest。
- mutation 后不修改缓存，而是重新读取 Host CLI truth并验证 typed postcondition。
  terminal outcome 为 `notDispatched`、`verified`、`executedUnconfirmed` 或
  `outcomeUnknown`；remote exit 0 不自动等于 verified。
- Container exec 只提供 non-interactive executable + argv。interactive PTY/stdin
  是新的跨模块 Terminal 设计，Gate 4 不实现，也不需要新增 ADR。
- Integration 只对 loopback、run-scoped `capsule-g4-*` Docker-in-Docker fixture
  destructive resources 执行；每个 test reset，最终 inventory/transport activity 为 0。
- 共享 NIOSSH output accumulator 超限后停止保留新字节，等待远端 channel 正常终态
  再返回 output-limit failure；timeout/cancellation 处理不终止输出。禁止在 child
  `channelRead`/`channelReadComplete` 内主动 close，因为 parent-buffered packet 的
  window-adjust 仍可能到达并触发 invalid child state。

影响：

- Trust/passphrase resume 必须保留同一 intent 或 plan/confirmation；Host selection、
  edit/delete、Vault lock、restore 与 shutdown 会清除 pending state、cancel 并等待 cleanup。
- cancellation 只能表明本地等待终止；若可能 dispatch，UI 显示 outcome unknown 并
  尝试安全 refresh，不展示 rollback success。
- Compose down/remove volumes/recreate、kill/remove/prune 等 elevated action 需要
  structured impact + 第二确认；confirmation 后 drift 要求重新 preview。
- 不新增依赖，不使用 Docker TCP API、legacy Compose、sudo/permission/group workaround。

官方依据：

- Docker CLI reference：`container/{start,stop,restart,kill,rm,exec}`、
  `image/{pull,tag,rm,prune}`、`compose/{pull,up,down,start,stop,restart,logs}`，
  2026-07-11 重新核对，所有页面返回 HTTP 200。

升级 ADR 条件：

- interactive exec/PTTY 与 Terminal 跨模块复用、Docker TCP/API transport、registry
  credential flow、持久化 mutation queue/history 或通用跨 runtime mutation engine。

## D-20260712-gate6-local-apple-container-core-contract

状态：Accepted

背景：

- Gate 6 在 Gate 5 已验证的 `LocalProcessRunner` 与 typed `AppleContainerAdapter`
  边界上增加 system service、container 和 image 的 read/mutation；不能退化为任意
  本机 command runner，也不能读取 Apple registry Keychain credential。
- Apple `container` 1.0.0/1.1.0 的 command placement、JSON、service readiness、
  image reference normalization 与 build/prune 隐含资源存在版本和配置差异。
- logs、pull、build、push 和 stats 可能长时间或大量输出；普通一次性 process result
  无法表达 backpressure、用户取消、截断、termination status 与 exactly-once cleanup。
- timeout/cancellation 或 post-truth failure 可能发生在本机 CLI 已 dispatch 后；没有可靠
  rollback 证明时不能把取消或 exit 0 宣称为 verified。

选择：

- `AppleContainerAdapter` 继续只暴露 typed operation；UI/AppModel 不接收 subcommand、
  shell string、PATH lookup、sudo 或任意 argv。所有 command 使用 absolute executable + argv。
- 新增 typed streaming local-process contract：单一 bounded admission window、consumer ack
  backpressure、独立 stdout/stderr event、sticky truncation、timeout/cancellation、精确
  termination/dispatch state，并等待 owned process/read sources exactly-once cleanup 后发布终态。
- Resource snapshot 独立表达 empty、unavailable、stale、last-known、partial parse 与 unknown，
  携带 `sampledAt`、CLI identity 与 capability version；不持久化第二套 runtime database。
- Mutation 使用 immutable `LocalRuntimeActionRequest`、impact 与 bound confirmation；preview
  与 dispatch argv 同源。prepare/execute 前分别重验 host、binary、service、capability、
  target、dependencies、affected resources、build/config/reference identity；drift fail closed。
- Post-dispatch 重新查询 CLI truth，结果固定为 `notDispatched`、`verified`、
  `executedUnconfirmed`、`partialApplication` 或 `outcomeUnknown`；cancellation 不声称 rollback。
- System start 固定 `--disable-kernel-install`，并在 dispatch 前验证 exact kernel/vminit
  readiness。Authenticated/unclassified registry pull/push 在 process dispatch 和 credential
  query 前阻断；唯一允许的 integration registry 是 anonymous loopback run-scoped fixture。
- Controlled real integration 使用 APFS clone app-root 与唯一 `capsule-g6-*` resource，保存
  完整前后 CLI/receipt/binary/service/inventory，禁止修改 pre-existing resource、真实软件
  install/update/downgrade/uninstall 或 external production registry push。

影响：

- 长输出对 slow consumer 有显式内存边界；取消后的资源回收与 outcome truth 可测试。
- Push 缺少独立 remote truth 时即使 exit 0 仍为 `executedUnconfirmed`。
- Real prune 发现 non-run-ID/infrastructure candidates 时阻断；不以虚假 rollback 或 mock
  success 代替 destructive proof。
- Gate 7 继续拥有 volumes、networks、registry login/logout/credential、Dashboard、
  Command History、Diagnostics 和 macOS polish。

官方依据：

- Apple `container` 1.0.0 commit `ee848e3ebfd7c73b04dd419683be54fb450b8779`、
  1.1.0 commit `5973b9cc626a3e7a499bb316a958237ebe14e2ed`、2026-07-12
  current source commit `5f277a9cbf8640d166e0c166df5ebbd31bf16408`，以及本机 1.1.0
  CLI/help/JSON/receipt/binary identity capture。

升级 ADR 条件：

- registry credential storage/login、持久化 local runtime history/database、通用跨 runtime
  streaming/mutation engine、privileged helper、后台 update/install 或任意 local command UI。

## D-20260712-gate7-apple-registry-credential-contract

状态：Accepted；安全与跨模块接口细节升级为 Accepted `ADR 0003`。

背景：

- Apple `container` 1.0.0/1.1.0 的 `registry login` 仅通过显式
  `--password-stdin` 接收 secret，并由 Apple CLI 保存到自身
  `KeychainHelper(Constants.keychainID)`；`registry list --format json` 只返回
  hostname、username 与时间元数据，`registry logout` 按规范化 hostname 删除。
- 现有 `LocalProcessRunner` 明确禁止 stdin；把 stdin 泛化到普通本机进程会扩大
  arbitrary local execution 与 secret 泄漏面。
- SSH credential 继续由 Capsule Encrypted Credential Vault 独占；Registry secret
  不属于 SSH Vault，不能静默复制、导入或 fallback。

选择：

- Apple CLI Keychain 是 Apple registry secret 的唯一 owner。Capsule 不直接调用
  Security.framework 读取、枚举、写入或删除该域，也不把 registry secret 保存到
  Capsule Vault、metadata、Audit、History、日志、diagnostics 或 fixture evidence。
- 新增仅接受 typed registry-login request 的 one-shot secret-input runner。secret
  只存在于调用方的一次性内存值与 child stdin pipe；spawn 后立即写入、关闭写端，
  timeout/cancel/output failure 必须 terminate、关闭 pipe、等待 process/read cleanup，
  再发布 `notDispatched` 或 `outcomeUnknown`。
- argv 固定为 `registry login --scheme <scheme> --username <account>
  --password-stdin <endpoint>`；secret 不进入 argv、environment、preview、result 或 error。
  普通 `LocalProcessRequest` 继续不支持 stdin，且没有 generic secret-input API。
- Login/logout plan 绑定 normalized endpoint、account、CLI binary/version/capability、
  registry metadata identity 与 sampled truth。Logout 即使官方 CLI 只按 endpoint 删除，
  Capsule 也要求当前 endpoint/account identity 精确匹配；任何 drift 阻断 dispatch。
- Post-dispatch 只通过 fresh `registry list --format json` metadata 验证。Login 要求目标
  endpoint/account 出现；logout 要求精确 identity 消失。取消不声称 rollback。
- 真实 authenticated 验证仅允许 loopback registry + 独立临时 Keychain；无法证明
  default/search-list 保存与恢复时，真实 credential lane 明确阻断，不触碰既有 entry。

影响：

- UI 可收集一次性 password/token，但 AppModel 必须先复制到局部值并立即清空输入状态；
  后续状态只能持有 non-secret identity 与 outcome。
- Audit 与 History 只记录 typed action、normalized endpoint/account identity、时间和结果；
  不记录 stdin、raw argv、stdout/stderr 或 Keychain payload。
- 不新增依赖，不改变 SSH Vault、Keychain 自动解锁禁令或普通 LocalProcess 合同。

官方依据：

- Apple `container` 1.0.0 `ee848e3ebfd7c73b04dd419683be54fb450b8779`、
  1.1.0 `5973b9cc626a3e7a499bb316a958237ebe14e2ed` 与 2026-07-12 current
  `5f277a9cbf8640d166e0c166df5ebbd31bf16408` 的 RegistryLogin/List/Logout、
  `KeychainHelper` 与 reference normalization 源码；本机 CLI 为同 commit 的 1.1.0。

升级 ADR 条件：

- 已满足并记录为 `ADR 0003`。若未来由 Capsule 直接操作 registry Keychain、保存
  refresh token、支持外部 production registry mutation 或复用为 generic stdin runner，
  必须替换该 ADR，不能静默扩展。
