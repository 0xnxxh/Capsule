# 产品简报

状态：Active
最后更新：2026-07-13

## 一句话定位

Capsule 是面向 macOS 用户的原生服务器与容器工作台：通过 SSH 连接远端服务器、查看状态、执行常用操作和进入终端，并在同一应用中管理远端 Docker/Compose 与本地 Apple `container`。

## 用户问题

日常服务器操作被拆散在 Host 清单、终端、命令笔记、Docker CLI、Compose CLI 和本地容器工具之间。用户需要的是一条连续工作流：先知道哪台服务器有问题，再安全连接和执行操作，随后直接检查或管理其容器；本机 Apple `container` 也应使用相同的透明交互，而不是成为另一套割裂工具。

## 产品能力

### 远端服务器工作台

- 添加、编辑和删除 SSH Server。
- 快速查看 reachability、latency、CPU、memory、disk、uptime 和 Last-Known 状态。
- 向选定服务器发送 Command Snippet，例如 `apt update`，并查看 stdout、stderr 和 exit status。
- 在 Capsule 内进入交互式 SSH Terminal 操控远端服务器。

### 远端 Docker 与 Compose 工作台

- 通过已有 SSH 连接发现远端 Docker Engine 与 Compose capability。
- 查看和管理 images、containers、logs、stats、inspect 和 ports。
- 查看和管理 Compose projects、services 和 containers。
- 默认不要求远端 Docker TCP API，也不自动安装 agent 或提升远端权限。

### 本地 Apple Container 工作台

- 查看和管理本机 Apple `container` 的 system、containers、images、volumes、networks 和 registries。
- 所有 mutation 使用可回指真实 CLI 的 command preview、结果与 destructive impact。
- 显示已安装版本和可用 capability；支持从官方来源检查、安装和更新 Apple `container`，并在更新前说明权限与运行中资源影响。

## 当前实现状态

当前 `Verified`：

- Host CRUD 与响应式 Precision Workbench。
- Capsule Encrypted Credential Vault。
- Password、OpenSSH Ed25519 private key、protected private key 三种 authentication。
- Known Host first-use/reject/changed-key。
- 固定只读 Linux Remote Probe、timeout、cancellation 和 Last-Known View。
- Audit、Settings、打包与启动验证。

当前 `Verified` 还包括：

- 单 Host Remote Command、Command Snippets、preview/confirmation、cancel 和结构化结果。
- 单前台 Interactive SSH Terminal。
- Remote Docker/Compose discovery、read 与 typed mutation。
- 本地 Apple `container` discovery、official signed installer plan/handoff、truthful outcome 与 Local Runtime UI。
- 本地 Apple `container` system service、containers 与 images typed read/mutation、streaming 与 truthful outcomes。
- 本地 Apple `container` volumes/networks、registry credential identity/login/logout、authenticated loopback image transfer、Dashboard、redacted Local Runtime History、Diagnostics、typed presets 与 macOS menu/handoff polish。
- System/Light/Dark、English/简体中文、760–1440px adaptive shell、统一 Capsule visible components、truth/failure/review/outcome surfaces、200% text 与关键辅助功能路径。

## 目标用户

- 管理少量 VPS、开发机或 homelab 的 macOS 用户。
- 需要快速识别服务器异常并立即执行维护操作的开发者或独立运维。
- 使用 Docker/Compose 管理远端服务，但不想暴露 Docker TCP API 的用户。
- 使用或评估 Apple `container`，需要 native GUI 和版本管理入口的开发者。

## 核心差异

- 从“状态 → 命令 → 终端 → 容器”形成同一 Host 上下文内的连续工作流。
- Remote Host、Remote Docker/Compose 和 Local Apple Container 共享交互原则，但保持 trust boundary、adapter 和 resource model 分离。
- UI 不维护第二套运行时真相，状态可回指 SSH probe、远端 CLI 或本地 Apple `container` CLI。
- 每个高风险动作先展示目标、渲染命令和影响，再执行并保留结构化失败。
- 默认本地存储，不以上传 Host、命令、输出或运行时信息换取功能。

## 成功定义

- 用户可快速添加 Server 并判断其当前或 Last-Known 健康状态。
- 用户可从 Host 页面执行受控命令或打开交互式 SSH Terminal。
- 用户不开放 Docker TCP API，也能查看和管理远端 Docker/Compose。
- 用户可在本机完成 Apple `container` 的资源管理、版本检查和明确确认的更新。
- 100% mutation 暴露真实结果；destructive action 展示影响对象；secret 不进入日志、history 或默认同步路径。

## 非目标

- 不做 Prometheus、Grafana、Datadog 或完整可观测性平台替代。
- 不安装远端 agent，不默认开启 Docker TCP API，不自动修改远端权限或加入 `docker` group。
- 不在近期做 Kubernetes dashboard、企业 RBAC、多租户或 cloud control plane。
- 不做 Docker API compatibility layer、内置 registry 或跨团队编排平台。
- 不为了兼容旧产品数据引入 silent fallback。
