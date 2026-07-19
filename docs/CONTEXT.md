# Capsule 上下文与术语

状态：Active
最后更新：2026-07-19
职责：定义跨产品、代码和文档使用的统一词汇。

## 产品与状态

### Capsule

macOS 原生、本地优先的服务器与容器工作台。展示名称为 `Capsule`；Swift target/module 使用 `CapsuleApp`、`CapsuleCore` 等 PascalCase 标识符。

### Implemented / Verified / Planned

- `Implemented`：代码存在。
- `Verified`：对应质量门已经通过。
- `Planned`：尚未交付，不得使用现在时暗示可用。

## Host 与 SSH

### Host

Capsule 管理的远端 SSH Server。Metadata 包含地址、端口、用户名、环境、标签和 Credential Reference，不包含 secret。Domain model 使用 `Host`，用户文案可使用 Server。

### Credential Reference

指向 Encrypted Credential Vault entry 的非秘密引用，包含 UUID、类型和展示信息。

### Encrypted Credential Vault

Capsule 自有的加密凭据文件，保存 SSH password、private key 和用户明确选择保存的 private-key passphrase。Master password 不持久化，应用重启后 Vault 回到 locked。

### Known Host Verification

首次 host key 的用户确认、拒绝和 changed-key 阻断流程。未知或变化的 key 不得静默接受。

### Remote Probe

通过 SSH 执行的固定、只读、编译期定义命令集合。它不接受用户命令，不等同于 Remote Command。

### Host Snapshot

一次 Remote Probe 的结构化结果，包含 latency、CPU、memory、root disk、uptime、`sampledAt` 和字段级问题。

### Last-Known

当前刷新失败时保留的最近一次有效 snapshot。UI 必须同时显示失败原因和采样时间，不得把旧数据表示为实时数据。

### Retained Refresh

刷新进行中继续显示上一份带原采样时间的有效 truth，并用局部活动指示标记“正在刷新”。刷新成功后原子替换；失败时转为带当前 failure 的 Last-Known。刷新期不允许基于旧 truth 发起 mutation。

## 远端执行

### Remote Command

用户明确发起、发送到单个 Host 的一次性非交互命令。结果分离 stdout、stderr、exit status、duration 和 failure。

### Command Snippet

可复用远端命令模板，包含 typed variables、风险级别、环境限制、timeout 和确认策略。Secret variable 只在执行时存在。

### Interactive SSH Terminal

独立 SSH PTY session，支持输入、输出、resize、keepalive、paste safety、disconnect 和 cleanup。它不是 Remote Command 的 streaming mode。

### Audit Record

本地安全审计记录，只保存 allowlisted identifier、动作、时间、结果和安全元数据。不得保存 secret、命令原文、Terminal input/output 或任意 raw runtime payload。

## 远端 Docker

### Remote Docker Context

绑定到一个 Host 的 Docker/Compose 能力与 sampled state。Capsule 通过该 Host 的 SSH transport 执行 typed Docker action，不默认使用 Docker TCP API。

### Compose Project

远端 Docker Compose CLI 报告的 project、services、containers、networks 和 volumes 集合。它不属于本地 Apple `container` resource model。

### Remote Runtime Snapshot

远端 Docker/Compose 查询的 runtime-only 结构化结果，绑定 Host、CLI/capability version、`sampledAt` 和 stale/error 状态。

## 本地 Apple container

### Local Runtime

本机 Apple `container` CLI、service、capability 和资源集合。它与 Remote Host/Remote Docker 属于不同 trust boundary。

### Capability Snapshot

根据 macOS、architecture、CLI identity/version、service 和 command availability 得到的只读能力描述。

### Runtime Update Plan

安装或更新前的 immutable plan，包含 current/target version、官方来源、权限、service interruption、运行资源影响和 post-update checks。

### Local Runtime Resource

Apple `container` 管理的 container、image、volume、network 或 registry identity。它不继承 Host 或 Remote Docker resource。

### Registry Credential Identity

Apple CLI 可公开的 registry endpoint、account 和时间元数据。Secret 由 Apple CLI Keychain domain 独占；Capsule 只通过专用 typed stdin runner 发送一次性 login secret。

### Local Runtime History

用户可查看的本地运行时操作历史，只保存 typed action、redacted target、时间和 outcome。它与 Audit 分离，不保存 raw argv/stdin/stdout/stderr。

### Local Runtime Diagnostics

用户显式导出的 privacy-safe JSON，只包含版本、capability、service、资源域状态/计数/时间和 redacted History 摘要。

## 通用运行时合同

### CLI Truth

GUI 的列表、详情和操作结果来自真实 SSH probe、远端 CLI 或本地 CLI。禁止维护无法对账的第二套资源数据库。

### Command Preview

执行前展示的 executable/argv 或渲染命令及目标/影响。Preview 与实际 dispatch 必须来自同一 immutable request，secret 必须 redacted。

### Drift

Preview 后，Host、credential、known-host、binary、capability、target、resource 或 dependency identity 发生变化。检测到 drift 必须阻断旧计划执行。

### Outcome

Mutation 的公开终态使用适用的 typed 集合，例如 `notDispatched`、`verified`、`executedUnconfirmed`、`partialApplication`、`outcomeUnknown`。Exit 0 或 cancellation 都不能自动表示 verified/rollback。

### Proportional Confirmation

最终审查页的执行按钮本身构成标准或 elevated 操作的显式确认；不可逆或有数据丢失风险的操作额外要求输入精确 target identity。该展示策略不替代 Core 的 immutable plan binding、confirmation validation 或 drift check。

### Feature Notice

属于当前功能且可恢复的错误/警告，以可关闭、非阻塞的局部通知展示。Known Host、passphrase、最终 destructive review、startup blocker 等安全或致命状态仍使用唯一阻塞 surface。
