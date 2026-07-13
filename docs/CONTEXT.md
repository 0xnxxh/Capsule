# Capsule 上下文与术语

状态：Active
最后更新：2026-07-13

## 产品边界

Capsule 是 macOS 原生、本地优先、可解释的服务器与容器管理工作台。

- `Implemented / Verified`：SSH Server 管理、安全凭据、Known Host、只读状态与 Last-Known 基座、Remote Command 和 Command Snippets。
- `Implemented / Verified`：Interactive SSH Terminal。
- `Implemented / Verified`：Remote Docker/Compose discovery、read 与 typed mutation。
- `Implemented / Verified`：Local Apple `container` discovery 与版本管理。
- `Implemented / Verified`：Local Apple Container system、container 与 image core。
- `Implemented / Verified`：Local volumes/networks、registry credential management、Dashboard、Local Runtime History、Diagnostics 与 macOS polish。
- `Implemented / Verified`：Gate 8 Precision Workbench 原生 UI/UX；semantic appearance、应用内 English/简体中文、响应式 shell、统一状态/复核 surface 与可访问性发布矩阵已通过。
- 不安装远端 agent，不默认开启 Docker TCP API，不自动提升远端权限。
- Kubernetes、企业 RBAC、云同步和多租户不属于近期范围；Docker Compose 是远端 Docker 工作流的明确目标。

## 状态标签

### Implemented

代码已存在，不能单独表示质量门已通过。

### Verified

实现已通过对应自动化或手动验证，并有证据位置。

### Planned

只有产品、设计、工程和验收意图，不代表当前可用。

## 当前领域术语

### Host / SSH Server

Capsule 通过 SSH 保存和管理的远端服务器资产，包含地址、端口、用户名、环境、标签和 Credential Reference，不包含 secret。正式 domain model 使用 `Host`，用户文案可使用 Server。

### Host Health

由最近一次 Host Snapshot 与失败原因推导的 `healthy`、`warning`、`offline` 或 `unknown` 状态。

### Host Snapshot

一次只读 Remote Probe 的结构化结果，当前包含 latency、CPU、memory、root disk、uptime、采样时间和字段级错误。

### Remote Probe

Capsule 通过 SSH 执行的固定 allowlisted 只读命令。当前命令编译在二进制内，不接受用户输入；原始输出解析后释放。

### Last-Known View

连接失败时展示最近一次有效 Host Snapshot，同时明确显示失败原因和快照时间。不得把旧数据伪装成实时状态。

### Credential Reference

metadata 指向 Encrypted Credential Vault entry 的非秘密引用，只保存 UUID、类型、展示名和时间信息。

### Encrypted Credential Vault

Capsule 自有的本地加密凭据容器，保存 SSH password、private key 和用户明确选择保存的 private-key passphrase。Vault 由 master password 解锁；master password 不持久化，app 重启后 locked。

### Known Host Verification

用户可见的 SSH host key 首次确认、拒绝和 changed-key 阻断流程。未知或变化的 key 不得静默接受。

### Audit Record

本地、用户可查看的操作记录。当前覆盖 Vault、Credential、Host、connection、trust、probe、Last-Known、Remote Command 和 Interactive SSH Terminal lifecycle；不得包含 secret、命令原文、terminal input/output 或未声明的原始远端输出。

## 当前远端操作术语

### Remote Command

用户明确发起并发送到单个 Host 的非交互命令。它可以是一次性输入，也可以由 Command Snippet 渲染产生；不同于当前固定 Remote Probe。

### Command Snippet

带变量、风险级别、环境限制、timeout 和确认策略的可复用远端命令模板，例如 Linux package update。

### Command Block

一次 Remote Command 的结构化 UI 记录，包含 Host、渲染命令、exit status、stdout、stderr、duration 和后续动作。

### Interactive SSH Terminal

基于 SSH PTY 的交互式 session，支持输入、终端输出、resize、keepalive、disconnect 和显式关闭。它不等同于执行一次 Remote Command。

当前合同为单 Host、单前台 session；Trust/passphrase resume 保留 immutable request，显式 Reconnect 创建新 request。terminal byte stream、input 和 transcript 仅存于当前进程，scrollback 与 pending I/O 有界。

## 当前远端容器术语

### Remote Docker Context

绑定到一个 Host 的远端 Docker Engine/CLI 能力。Capsule 通过该 Host 的 SSH transport 执行 typed Docker action，不默认连接 Docker TCP API。

### Compose Project

由远端 Docker Compose CLI 报告的 project、services、containers、networks 和 volumes 集合。它属于 Remote Docker Context，不属于本地 Apple Container 资源模型。

### Remote Runtime Snapshot

远端 Docker/Compose 查询的结构化结果，必须记录 Host、采样时间、CLI/capability version 和 stale/error 状态。

## Apple container 术语

### Local Runtime

本机 Apple `container` service、CLI 和其管理的资源集合。它与 Remote Host/Remote Docker 是不同信任边界。

### Capability Snapshot

基于 macOS、Apple silicon、CLI installed version、system service 和 command availability 生成的只读能力描述。

### Runtime Version State

Apple `container` 的 `missing`、`unsupported`、`outdated`、`current` 或 `unknown` 状态，包含当前版本、可用目标版本、来源和检查时间。

### Runtime Update Plan

用户确认安装或更新前的结构化计划，包含 current/target version、官方来源、命令或安装动作、权限、service interruption、running container impact 和更新后验证步骤。

### CLI Truth

GUI 列表、详情和操作结果来自实际远端或本地 CLI 输出；禁止维护无法对账的第二套运行时状态。

### Command Preview

mutation 前展示将执行的 executable/argv 或远端渲染命令及受影响对象。Secret 必须 redacted；preview 与实际执行必须来自同一 command model。

### Command Result

一次执行的结构化结果：target、command、startedAt、duration、termination status、stdout、stderr 和 redaction metadata。

### Destructive Impact

删除、prune、kill、Compose down 或 system/update 操作前展示的对象、依赖、空间/停机影响和不可逆性。

### Local Container Resource

Apple `container` 管理的 container、image、volume、network 或 registry context。它不是 Host 或 Remote Docker resource 的子类型。

### Registry Credential Identity

Apple `container registry list --format json` 暴露的 endpoint、account 与时间元数据。Registry secret 仍由 Apple CLI Keychain 域独占；Capsule 不读取、导入、展示或复制 secret，只通过一次性 typed stdin 完成 login。

### Local Runtime History

用户可见的本地运行时操作记录，只保存 typed action、redacted target、时间与 five-outcome 结果。它与安全 Audit 分离，不保存 argv、stdin、stdout/stderr、inspect JSON、Terminal transcript 或 secret。

### Local Runtime Diagnostics

用户显式导出的 privacy-safe 版本化 JSON artifact。内容只含 CLI/capability/service 与各资源域的状态、计数、时间及 redacted History 摘要；默认排除 Host/IP/username/path/secret/raw command/raw output/inspect payload。

## 命名规则

- 产品展示名：`Capsule`。
- Swift module/target/type：PascalCase，例如 `CapsuleCore`、`CapsuleError`。
- Apple 官方产品和 CLI：Apple `container`；不要写成 Apple Container Engine 等自创名称。
- Docker Compose 用户概念使用 `Compose Project`，命令能力按目标 Host 实际可用版本检测。
- shell/path/container fixture：`capsule`；environment variables：`CAPSULE_*`。
- 计划能力必须显式标记 `Planned`，不得用现在时暗示已实现；进入实现但尚未完成发布门禁时标记 `Implemented / Verification blocked` 或 `Implemented / Verification in progress`。
