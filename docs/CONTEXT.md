# Hostlight 上下文

状态：Draft  
最后更新：2026-07-08

## 产品边界

Hostlight 是 macOS 原生 SSH 服务器工作台。

默认前提：

- SSH 是信任边界。
- 本地优先，不默认上传服务器信息、凭据、命令输出或远端路径。
- 不使用 Apple Keychain 保存或管理 Hostlight 凭据。
- Password、private key 和用户明确选择保存的 private-key passphrase 由 Hostlight Encrypted Credential Vault 在本地加密保存；Vault 由用户主密码解锁。
- 不安装远端 agent。
- 不默认开启 Docker TCP API。
- 官网直发版本优先，App Store 能力差异后置验证。

## 术语表

### Host

远端机器在 Hostlight 中保存和管理的服务器资产。

包含连接身份、分组元数据、健康状态、文件路径、命令历史和审计历史。

避免使用：Server row、session string、machine entry。

### Workspace

Host、Group、Smart View、Snippet 和 Audit Record 的顶层本地组织空间。

避免使用：Organization、project。除非未来定义 Team/Vault 产品模型，否则不要把 Workspace 称为 team。

### Group

Workspace 内用户定义的一组 Host。

避免使用：Folder。

### Tag

用于筛选、搜索和视觉分类 Host 的轻量标签。

当一个 Host 可以拥有多个标签时，不要把 Tag 称为 Group。

### Environment

Host 的风险分类，例如 production、staging、development、homelab。

当风险策略依赖这个值时，不要把 Environment 称为普通 Tag。

### Health Indicator

Host 当前或最后已知状态的紧凑用户可见摘要，异常时必须给出原因。

避免使用：没有原因的红点。

### Host Snapshot

最近一次本地保存的 Host 观测结果，包含 reachability、健康指标、Docker summary 和采集错误。

避免使用：Monitoring event、telemetry record。

### Last-Known View

基于最近 Host Snapshot 和 Audit Record 展示的离线 Host 详情。

已有 Host 离线时应展示 Last-Known View，而不是空状态。

### Remote Probe

Hostlight 通过 SSH 运行的只读采集命令，用于生成 Host Snapshot。

Remote Probe 必须 allowlisted、bounded、parsed、redacted，并独立审计。

避免使用：Silent background command、generic Remote Action。

### Remote Action

Hostlight 通过 SSH 或 SFTP 发起的远程操作，会改变远端状态或获取用户选择的远端数据。

Remote Action 必须可预期、可取消、可审计。危险动作必须确认。

避免使用：Background job。

### Docker Action

通过 Host 的 SSH trust channel 影响 Docker 状态的 Remote Action。

避免使用：Docker API call，除非实现确实不再是 SSH-first 合同。

### Destructive Docker Action

可能删除 container、image、volume、network 或 build cache 的 Docker Action。

避免使用：cleanup、prune shortcut。

### Transfer Job

一个排队的 SFTP 上传或下载任务，包含进度、冲突处理、取消和重试状态。

避免使用：File copy，除非不涉及队列行为。

### Conflict Resolution

用户对 Transfer Job 路径冲突做出的明确处理决定。

避免使用：Silent overwrite。

### Command Snippet

带变量、环境约束和风险等级的可复用命令模板。

避免使用：Macro、script、automation，除非它执行多步逻辑。

### Command Run

一次渲染后的 Command Snippet 或 ad hoc command 在单个 Host 上的执行。

避免使用：Terminal session、log line。

### Command Block

Command Run 的结构化 UI 记录，包含渲染后的命令、时间、exit code、stdout、stderr 和后续动作。

避免使用：Raw terminal output。

### Audit Record

本地、用户可查看的记录，覆盖连接、信任决策、Remote Probe 生命周期、Last-Known View 访问、Credential Reference 生命周期、Remote Action、Docker Action、Transfer Job 和 Command Run。

避免使用：Analytics event、cloud log。

### Credential Reference

Hostlight metadata 指向 Encrypted Credential Vault 中 secret material 的非秘密本地引用。

Credential Reference 本身不得包含 password、private key、passphrase、Vault master password 或可还原 secret 的派生数据。

避免使用：Password field、secret copy。

### Encrypted Credential Vault

Hostlight 自有的本地加密凭据容器，用于保存 SSH password、private key 和用户明确选择保存的 private-key passphrase。

Vault 由用户提供的 master password 解锁；Hostlight 不保存 master password，也不依赖 Apple Keychain 自动解锁。

避免使用：Keychain、system credential store、plaintext credential database。

### Known Host Verification

用户可见的 SSH host key 信任决策，包括首次确认和 changed-key 警告。

避免使用：Silent SSH acceptance。

## 命名规则

- 文档中的用户可见概念优先使用术语表中的英文名。
- 中文说明可以保留，但概念名第一次出现时使用英文。
- Feature gate、Audit Record kind、data model object 使用 PascalCase 或英文短语，避免同义词漂移。
