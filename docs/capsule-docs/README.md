# Apple Container GUI 文档集

本目录记录早期 Apple `container` 单一产品方向的来源材料。它不是当前 UI/UX source of truth；正式目标以 `docs/design/00-design-system.md` 为准，当前产品边界以 `docs/` 顶层产品、工程、安全和 QA 文档为准。

## 阅读顺序

1. [产品策略](product-strategy.md): 定位、用户、范围、成功指标和风险边界。
2. [竞品分析](competitive-analysis.md): Apple Container 专属 GUI 与主流 container GUI 的功能对照。
3. [UX 规格](ux-spec.md): 早期 Apple `container` 方向的信息架构与视觉来源；不得覆盖当前 Precision Workbench 规范。
4. [技术架构](technical-architecture.md): CLI 封装、数据模型、命令执行、安全和测试策略。
5. [路线图](roadmap.md): MVP、Alpha、Beta、1.0 的交付拆分和验收标准。

## 产品一句话

面向 macOS 开发者的 Apple Container 原生 GUI：用简洁的三栏界面管理 containers、images、volumes、networks、registries 和 system service，并在每个操作前展示真实 CLI 命令与影响范围。

## 核心取舍

- 不做 Docker Desktop 的全量替代品。
- 不在 MVP 做 Kubernetes、Compose、远程团队管理和企业 RBAC。
- 不维护第二套 runtime 状态，GUI 状态必须来自 Apple `container` CLI 或官方 API。
- 不隐藏危险操作，删除、prune、force kill、system stop 必须显式确认。
- 不为了“简单”牺牲可回到 CLI 的透明性。

## 资料来源

本轮文档基于 2026-06-14 的公开资料与官方文档整理，后续实现前需重新核对 `container` 当前版本命令面。

- Apple `container` README: https://github.com/apple/container
- Apple `container` command reference: https://github.com/apple/container/blob/main/docs/command-reference.md
- Apple Container Desktop discussion: https://github.com/apple/container/discussions/1706
- Docker Desktop docs: https://docs.docker.com/desktop/
- Docker Desktop usage docs: https://docs.docker.com/desktop/use-desktop/
- Podman Desktop container docs: https://podman-desktop.io/docs/containers
- Rancher Desktop docs: https://docs.rancherdesktop.io/
- OrbStack docs: https://docs.orbstack.dev
- Portainer docs: https://docs.portainer.io/

## 当前结论

已有产品证明需求成立，但早期 Apple Container GUI 多数停留在“把 CLI 按钮化”。本项目应把差异化压在三点：macOS 原生体验、命令透明度、危险操作解释。
