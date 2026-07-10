# 决策日志

状态：MVP-0 Decisions Accepted
最后更新：2026-07-10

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

- Hostlight 的 MVP-0 需要 SSH、known_hosts、应用自有 Encrypted Credential Vault 和本地文件访问等能力；不使用 Apple Keychain。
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

- Hostlight 必须支持 password、private key 和 passphrase-protected private key authentication。
- 产品明确禁止使用 Apple Keychain。
- Secret 不能进入 Host metadata、日志、Audit Record 或默认同步路径。

选择：

- Hostlight 使用应用自有的本地 Encrypted Credential Vault。
- Vault 由用户 master password 解锁；master password 不持久化，app 重启后必须重新解锁。
- Credential Reference 只保存 Vault entry id 和非秘密展示信息。
- Password、private key 和用户明确选择保存的 passphrase 可以进入 Vault。
- 密码学实现必须采用成熟库、memory-hard KDF 和 authenticated encryption；具体库、算法、参数与迁移格式由 ADR 决定。
- `ssh-agent` 不属于 MVP-0 必需认证路径，也不能替代 password、private key 或 private key + passphrase。

影响：

- 首次使用需要创建 Vault master password，之后每次 app 启动需要解锁。
- Hostlight 无法通过系统凭据恢复 master password，UI 必须提前说明不可恢复风险。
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
- 连接、NIOSSH pipeline、session channel、静态 probe 和输出上限由 Hostlight 直接管理。
- timeout/cancellation 使用 Hostlight 自有的 exactly-once race coordinator；先返回确定错误并关闭 channel，不等待第三方 future 退栈。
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
