# Capsule 文档中心

状态：Active
最后更新：2026-07-12

## 产品定义

Capsule 是 macOS 原生、本地优先、可解释的服务器与容器管理工作台。

产品目标覆盖：

1. 添加和管理 SSH Server。
2. 快速查看 Server 状态与 Last-Known 信息。
3. 向目标 Server 发送 Command Snippet 并查看结构化结果。
4. 在应用内进入交互式 SSH Terminal。
5. 通过 SSH 查看和管理远端 Docker images、containers 与 Compose projects。
6. 作为本地 Apple `container` GUI，管理资源、system 和 Apple `container` 版本更新。

当前 `Verified` 包含 SSH Safe Host Visibility 基座、Gate 0 SSH hardening、Gate 1 Remote Command/Command Snippets、Gate 2 Interactive SSH Terminal、Gate 3–4 Remote Docker/Compose、Gate 5 Apple `container` discovery/version management、Gate 6 Local Apple Container system/container/image Core，以及 Gate 7 volumes/networks/registry、Dashboard、redacted History、Diagnostics 与 macOS polish。

## 核心原则

- Native calm：使用 macOS 原生 split view、sheet、popover、menu 和 keyboard interaction。
- Local-first：默认不上传 Host、路径、命令输出、凭据或运行时状态。
- Runtime truth：状态来自 SSH probe、目标 Host 的 Docker/Compose CLI 或本机 Apple `container` CLI。
- Explicit failure：错误暴露阶段、原因和恢复建议，禁止 silent fallback 和 mock success。
- Visible impact：远程动作和本地容器 mutation 显示目标、渲染命令和影响范围。
- Boundary separation：用户自由命令、Remote Docker/Compose typed action、Local Apple Container typed action 使用不同执行边界。
- User-controlled update：Apple `container` 安装和更新必须显示来源、版本与影响，并由用户确认。

## 当前兼容边界

Capsule 只读取 `CAPSULE_*` 环境变量、`Application Support/Capsule` 和 `capsule-vault` 加密域。身份切换前的目录、变量和 Vault 不会被自动发现或迁移。

## 阅读顺序

1. `docs/CONTEXT.md`：统一术语、状态标签和产品边界。
2. `docs/product/00-product-brief.md`：定位、目标用户和非目标。
3. `docs/product/01-roadmap.md`：已交付基座和后续 Gates。
4. `docs/product/02-requirements.md`：六项目标对应的需求与验收。
5. `docs/design/00-design-system.md`：Precision Workbench 目标设计 source of truth；原生改造状态为 `Planned`，HTML prototype 已验证。
6. `docs/design/prototype/README.md`：可运行 HTML/CSS 参考原型与精选证据。
7. `docs/design/CODEX-UI-UX-REDESIGN-GOAL.md`：在新 Codex session 启动完整 SwiftUI 改造的 `/goal` prompt。
8. `docs/engineering/00-architecture.md`：当前架构与四类执行边界。
9. `docs/security/00-security-policy.md`：SSH、Remote Docker/Compose、Local Apple Container 和版本更新安全合同。
10. `docs/qa/00-verification.md`：验证矩阵与发布证据入口。
11. `docs/PLAN.md`、`docs/TASKS.md`：总体计划和当前执行状态。

## 来源材料

`docs/capsule-docs/` 是早期 Apple `container` 单一产品方向的来源材料。它曾把 Remote Host、Compose 和 Apple `container` 自身更新排除在 MVP 外，这些边界已被当前产品目标取代；正式规范以 `docs/` 其余文档为准。

进入 Apple `container` 开发前，必须重新核对当时的 Apple 官方安装、版本、更新和 CLI command surface。

## 文档维护规则

- 每项能力必须标记 `Implemented`、`Verified` 或 `Planned`。
- 产品事实写入 `docs/product/`；工程选择写入 decision log，跨模块不可逆决策升级 ADR。
- 新 Gate 开发前同时具备需求、设计状态、安全合同、工程边界和 QA 位置。
- 当前进度写入 `docs/TASKS.md`；长期顺序写入 `docs/PLAN.md` 和 roadmap。
- UI/UX 目标、component contracts 与响应式矩阵写入 `docs/design/00-design-system.md`；prototype 只作设计参考，不作为生产依赖或实现状态证据。
