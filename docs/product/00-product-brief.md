# Capsule 产品简报

状态：Active
最后更新：2026-07-19
职责：定义产品定位、用户价值、当前能力和非目标。

## 一句话定位

Capsule 是面向 macOS 用户的原生服务器与容器工作台：从一个 Host 上下文查看状态、执行命令、进入 Terminal、管理远端 Docker/Compose，并以相同的透明原则管理本机 Apple `container`。

## 用户问题

日常服务器维护通常被分散到 Host 清单、SSH client、命令笔记、Docker/Compose CLI 和本地容器工具。用户需要一条连续工作流：

1. 快速判断目标是否健康以及数据是否新鲜。
2. 在明确 Host、命令和风险后执行操作。
3. 在同一上下文查看真实 CLI 结果并处理失败。
4. 不用开放 Docker TCP API、安装远端 agent 或把 secret 上传到服务端。
5. 交互立即反馈，刷新不清空当前数据，普通失败不反复打断上下文，高风险确认步骤与实际风险成比例。

## 当前产品能力

### 远端 Host

- Host CRUD、标签和环境。
- Capsule Encrypted Credential Vault。
- Password、OpenSSH Ed25519 private key、protected private key authentication。
- Known Host Verification。
- 固定只读 Remote Probe、Host Snapshot、fresh/stale/Last-Known。
- Remote Command、Command Snippets 和单前台 Interactive SSH Terminal。

### 远端 Docker/Compose

- 通过 Host 的 SSH transport 发现 Docker Engine 与 Compose capability。
- 查看 images、containers、stats、logs、ports、inspect 和 Compose projects。
- 执行 typed container/image/Compose mutation，并在执行前显示 impact 与 drift。

### 本地 Apple container

- 发现 CLI、service、version 和 capability。
- 生成官方来源约束下的 install/update plan 与 user-confirmed handoff。
- 管理 system、containers、images、volumes、networks 和 registries。
- 提供 redacted Local Runtime History 和 privacy-safe Diagnostics。

### 原生工作台

- System/Light/Dark appearance。
- English/简体中文。
- 760–1440px 自适应 Application Sidebar、context navigation 和 workbench。
- 统一 retained-refresh/empty/fresh/stale/Last-Known/failure/review/outcome surface；普通错误使用非阻塞 feature notice。
- 独立 UI feature owner 与 75ms 流式展示合并，避免无关状态和高频 chunk 触发整页重绘。
- Keyboard、VoiceOver 基础路径、Reduced Motion 和 200% text 验证。

以上能力当前为 `Verified`；精确行为以 [requirements](02-requirements.md) 和 [verification](../qa/00-verification.md) 为准。

## 目标用户

- 管理少量 VPS、开发机或 homelab 的 macOS 用户。
- 需要从状态快速进入维护操作的开发者和独立运维。
- 使用远端 Docker/Compose，但不希望暴露 Docker TCP API 的用户。
- 使用或评估 Apple `container`，需要 native GUI 和透明版本/资源管理的开发者。

## 核心差异

- **连续上下文**：状态 → 命令 → Terminal → 容器，不必在多个工具间重新选择目标。
- **真实来源**：UI 状态可回指 SSH probe、远端 Docker/Compose CLI 或本地 Apple `container` CLI。
- **边界分离**：自由命令、SSH PTY、Remote Docker mutation 和 Local Runtime mutation 不共享万能 runner。
- **明确影响**：高风险操作展示目标、preview、依赖与不可逆性；失败不包装为成功。
- **本地优先**：Host、凭据、命令结果和 runtime state 默认不上传。

## 成功定义

- 用户能区分 current、stale、Last-Known 和 unavailable。
- 用户能在明确目标和风险后执行远端命令或打开 Terminal。
- 用户无需 Docker TCP API 即可管理远端 Docker/Compose。
- 用户能管理本机 Apple `container` 资源并理解更新影响。
- Secret 不进入 metadata、Audit、History、日志、诊断或源码；mutation outcome 不虚构 rollback/success。
- 受控 20 次交互样本记录 p50/p95；常用导航和刷新反馈目标 p95 不超过 100ms，且结果必须来自当前构建证据。

## 非目标

- Prometheus/Grafana/Datadog 等完整可观测性平台。
- Kubernetes、Docker Swarm、企业 RBAC、多租户或 cloud control plane。
- 远端 agent、自动 sudo/chmod/group workaround 或默认 Docker TCP API。
- 内置 registry、通用 shell automation、AI autonomous operations。
- 无用户确认的批量 mutation 或静默自动更新。
- 为旧数据或旧命令路径提供 silent fallback。
