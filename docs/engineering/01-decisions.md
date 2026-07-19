# Capsule 工程决策

状态：Active
最后更新：2026-07-19
职责：记录仍然约束当前实现的关键选择、理由和重新评估条件。

## D1 Capsule 自有 Encrypted Credential Vault

**决定**：SSH password、private key 和可选 passphrase 存入 Capsule 自有 Vault；master password 不持久化。Vault 使用 Argon2id 1.3 + XChaCha20-Poly1305-IETF、随机 salt/nonce、版本化 envelope、AAD 和原子 `0600` 文件写入。

**理由**：产品要求三种认证独立可用，同时禁止 secret 进入 metadata、Audit 和 silent Keychain/ssh-agent fallback。

**重新评估**：更换密码学格式、引入系统凭据 owner、跨设备同步或自动解锁时必须设计显式迁移和新决策。

## D2 离线 xterm.js Terminal emulator

**决定**：内置 Terminal 使用固定版本、license/checksum 可验证的离线 xterm assets，由本地 `WKWebView` 承载；CSP、ephemeral store、navigation/network denial、consume-only OSC 和 native paste policy 锁定副作用。

**理由**：自研 ANSI parser 不可靠；其他候选在当前构建或本地文件副作用边界上不满足要求。

**重新评估**：替换 emulator、允许网络/链接/clipboard、改变 resource packaging 或引入新的 WebKit bridge message 时。

## D3 Apple CLI 独占 registry secret

**决定**：Apple CLI Keychain 是 Apple registry secret 的唯一 owner。Capsule 只通过专用 typed runner 把一次性 secret 写入 child stdin；generic `LocalProcessRunner` 保持 stdin-free。

**理由**：避免 Capsule Vault 与 Apple CLI Keychain 双 owner，也避免 secret 进入 argv/environment/log/metadata。

**重新评估**：直接调用 Security.framework、保存 token、支持 production registry automation 或开放 generic stdin runner 时。

## D4 执行边界按 intent 分离

**决定**：Remote Probe、Remote Command、SSH PTY、Remote Docker/Compose 和 Local Apple Runtime 各自拥有 typed request/service/adapter，不能合并为公开的万能 command runner。

**理由**：它们的 trust、I/O、output、timeout、confirmation 和 cleanup 合同不同；统一入口会扩大注入和误操作面。

**重新评估**：只有在能证明不扩大任一现有边界并具备同等 typed contract/verification 时。

## D5 Runtime truth 不持久化为第二套资源库

**决定**：Remote Docker 与 Local Runtime resources 默认 runtime-only，携带 target、CLI/capability identity、`sampledAt` 和 stale/error。允许显示 Last-Known，但不得 optimistic mutation。

**理由**：CLI/daemon 是权威来源；持久化资源副本会产生不可对账状态。

**重新评估**：若未来需要离线历史分析，必须使用明确的 event/snapshot product contract，而不是复用当前 cache。

## D6 Mutation 使用 immutable plan 与 five-outcome truth

**决定**：Mutation 采用 prepare plan → user confirmation → drift check → dispatch → post-action truth。公开结果不能只依赖 exit code，使用 not-dispatched、verified、executed-unconfirmed、partial-application、outcome-unknown 等 typed outcome。

**理由**：远端或本地进程可能在 timeout/cancel/post-refresh failure 前已经产生副作用；无法证明 rollback 时必须诚实表达不确定性。

**重新评估**：只有当目标系统提供可证明的 transaction/rollback contract。

## D7 Local process 必须是 absolute executable + argv

**决定**：本机执行不继承完整 environment，不使用 `/bin/sh -c`、PATH lookup、launcher executable、generic stdin 或 PTY。长输出使用独立 streaming runner。

**理由**：限制命令注入、环境泄漏、无限输出和不受控 child lifecycle。

**重新评估**：新增 privileged helper、任意本机命令 UI 或通用 streaming API 时。

## D8 Start Audit 可以阻断，terminal Audit 不覆盖真实结果

**决定**：需审计操作在 dispatch 前持久化 start record；失败则不发送。执行后的 terminal Audit 失败通过 `auditPersistenceFailed` 暴露，但保留真实 runtime outcome。

**理由**：既不能执行无起始审计的高风险动作，也不能把审计存储故障伪装成远端操作失败。

## D9 Apple runtime install/update 使用 user-controlled handoff

**决定**：只接受重新核对的官方 release metadata/asset/digest/signature；生成 immutable update plan，用户确认后交给系统 Installer。Capsule 不捕获管理员密码、不运行 silent sudo，也不把 handoff 当成功。

**重新评估**：引入后台更新、privileged helper、自动安装或新的官方 distribution mechanism 时。

## D10 App preference 与业务 metadata 分离

**决定**：Appearance、language 和 sidebar expansion 使用 app-target preference store；Host、Vault、Snippet、Audit 和 Local Runtime workflow metadata 继续由业务 persistence owner 管理。

**理由**：纯 presentation preference 不应改变 metadata schema、backup 或 domain transaction。

## D11 文档与验证以当前真值为中心

**决定**：权威文档只保留当前合同、计划和最新验证入口；完成 Gate 的逐步记录、旧原型和单次 prompt 不作为持续维护的第二套真值。历史细节由 Git 保存。

**理由**：重复的路线、证据和设计来源已经产生冲突与导航成本。

## D12 UI 使用属性级 Observation 与合并发布

**决定**：`AppModel` 保留 `@MainActor` 动作 façade；Workspace、Host、Security Prompt、Remote Command、Terminal、Remote Docker、Local Runtime、Streaming Presentation 使用独立 `@Observable` owner，feature root 直接 `@Bindable` 对应 owner。兼容 forwarding property 只服务现有动作/测试迁移。Local Runtime stream presentation 以 75ms cadence 合并发布并在终态 flush。

**理由**：广播式 `@Published` 使任一变化重算所有观察 View，逐 chunk mutation 又放大失效频率；两者是交互卡顿的主要展示层来源。

**重新评估**：owner 边界需要跨进程/scene、系统 Observation 行为或最低平台发生变化时。

## D13 Confirmation 与阻塞层按风险比例化

**决定**：最终按钮直接确认 standard/elevated plan；不可逆或数据丢失操作增加精确 target identity proof。Core confirmation、plan binding、drift 和 post-truth 不变。只有 Trust/passphrase、最终 review 和 security/fatal state 阻塞背景。

**理由**：重复 checkbox 和连续 modal 增加点击与认知成本，但不提供额外的 typed 安全证明；target proof 只保留在误操作后果不可逆的边界。

**重新评估**：风险模型、法律合规要求、批量操作或 Core confirmation contract 改变时。

## 决策维护

当选择被替换时，直接更新本文件并写明旧选择、迁移和兼容影响。只有跨模块、安全/隐私、持久化、分发或替换成本高的决策才进入此处；普通实现细节属于代码和测试。
