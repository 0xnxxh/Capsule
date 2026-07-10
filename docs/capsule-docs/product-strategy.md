# 产品策略

## 背景

Apple `container` 是 Apple 面向 macOS 的 Linux container 工具，使用轻量虚拟机运行容器，Swift 实现并针对 Apple silicon 优化。它支持 OCI-compatible images，可从标准 registry pull/run，也可 build/push 镜像。

当前问题不是“macOS 有没有容器 GUI”，而是 Apple `container` 的交互仍主要停留在 CLI。已有 Apple Container GUI 项目说明用户需要可视化管理，但大多数方案容易滑向 Docker Desktop 克隆，或者只把命令包装成按钮。

## 产品定位

产品名称暂定: `Capsule`

定位: macOS-first Apple Container Control Center。

一句话: 用原生、安静、可解释的 GUI 管理 Apple `container` 的本地容器开发环境。

## 目标用户

### 主要用户

- macOS Apple silicon 开发者。
- 已理解 container 基本概念，但不想反复记 `container` 子命令和 flags。
- 需要查看 logs、stats、ports、volumes、images、system status 的日常开发者。

### 次要用户

- 正从 Docker Desktop、OrbStack、Podman Desktop 切换或评估 Apple `container` 的用户。
- 想把 CLI 命令可视化给团队或新成员的技术负责人。
- 需要本机干净容器环境，但不需要 Kubernetes 和企业控制面的独立开发者。

### 非目标用户

- 需要 Kubernetes-heavy 工作台的团队。
- 需要远程主机、RBAC、审计、多租户和策略控制的企业平台用户。
- 只想用 Docker-compatible API 替代 Docker Desktop 的用户。

## 用户问题

1. Apple `container` 命令面增长较快，用户难以记住 run/build/system/image/network/volume 的完整选项。
2. CLI 输出分散，开发时需要同时看 container 状态、logs、stats、ports、volumes 和 inspect JSON。
3. 删除、prune、system stop 等危险操作影响不直观。
4. 新用户需要知道当前 macOS、Apple silicon、service status、CLI version 是否满足条件。
5. 容器 GUI 常见做法是隐藏命令细节，导致失败后用户难以回到 CLI 排障。

## 产品原则

### 1. CLI truth

GUI 不维护第二套运行时真相。列表、详情、状态刷新和操作结果必须能回指 `container` CLI 或官方 API。

### 2. Command transparency

任何创建、启动、构建、删除、prune、login、system 操作都展示即将执行或已经执行的命令。用户可以复制命令回到 Terminal。

### 3. Native calm

界面像 macOS 工具，不像 SaaS dashboard。优先 split view、toolbar、inspector、sheet、popover、command palette 和 menu bar extra。

### 4. Danger made visible

危险操作必须展示影响对象、不可逆性、资源占用和恢复方式。禁止 silent fallback 和 mock success。

### 5. Small surface, deep utility

MVP 只覆盖本地 container 生命周期、images、volumes、networks、registries 和 system service。把每个核心路径做深，不堆大而浅的入口。

## MVP 范围

### 必须做

- Onboarding: 检查 `container` 是否安装、版本、macOS 支持、Apple silicon、system service status。
- Dashboard: system status、running/stopped containers、image count、volume count、disk usage、recent errors。
- Containers: list、detail、start、stop、kill、delete、logs、stats、exec shell、copy files、inspect JSON。
- Run container: image、name、ports、env、volumes、resources、network、platform、advanced flags、command preview。
- Images: list、pull、build、tag、push、delete、prune、inspect。
- Volumes: list、create、inspect、delete、prune、usage hint。
- Networks: list、create、inspect、delete、prune。
- Registries: login、logout、list known auth status when available。
- System: start、stop、status、version、df、logs、DNS/property overview。
- Errors: structured failure panel with command, exit code, stderr, suggested next action。

### 明确不做

- Kubernetes dashboard。
- Compose/project orchestration。
- Remote host management。
- Multi-user accounts/RBAC。
- Cloud image scanning/security suite。
- Full Docker API compatibility layer。
- 内置 registry 或镜像市场。

## 成功指标

### 产品可用性

- 新用户从首次打开到跑起 `nginx` 容器小于 3 分钟。
- 90% 常用容器操作不需要打开 Terminal。
- 所有 destructive actions 都能在确认界面看到影响对象。

### 技术可信度

- CLI operation failure 不被吞掉，100% 展示 exit code 和 stderr。
- UI 状态刷新和 CLI 查询结果一致。
- command preview 与实际执行命令一致。

### 留存信号

- 用户每次开发 session 至少使用 logs、stats、exec、run/build 中两个以上能力。
- 用户复制 CLI 命令的比例可作为“透明度被使用”的指标，而不是负面指标。

## 风险

### Apple `container` 版本变化

项目仍在快速演进，命令可用性会随 macOS 和 release 变化。需要 adapter 层做 version capability detection。

### GUI 过度承诺

如果首版加入 Kubernetes、Compose、远程环境，会拖慢核心体验。MVP 必须坚持 local-first。

### 与现有 GUI 同质化

仅做 list/start/stop/logs 会与已有 Apple Container GUI 重叠。必须把命令透明度、危险解释和 macOS 原生细节做成产品记忆点。

### 权限与安全

`container system start/stop`、安装路径、registry credentials、file copy 和 host mounts 涉及权限。需要明确授权边界和 Keychain 策略。
