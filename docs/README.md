# Capsule 文档中心

状态：Active
最后更新：2026-07-19
职责：说明文档边界、阅读路径和维护规则。

## 项目概览

Capsule 是 macOS 15+ 原生、本地优先的服务器与容器工作台。当前产品把三类能力放在同一应用中，同时保持各自的信任与执行边界：

1. 通过 SSH 管理远端 Host、查看健康状态、执行命令和使用交互式 Terminal。
2. 通过同一 Host 的 SSH transport 查看和操作远端 Docker/Compose。
3. 通过 typed local process adapter 管理本机 Apple `container` 资源和版本。

当前代码基线为 Swift 6 + SwiftPM，包含 `CapsuleCore` library、`Capsule` executable 和受控 Apple runtime fixture executable。

## 文档地图

| 文档 | 唯一职责 |
|---|---|
| [CONTEXT.md](CONTEXT.md) | 统一领域术语和状态标签 |
| [product/00-product-brief.md](product/00-product-brief.md) | 产品定位、用户、价值与非目标 |
| [product/01-roadmap.md](product/01-roadmap.md) | 已交付基线和明确的后续范围 |
| [product/02-requirements.md](product/02-requirements.md) | 当前行为需求与验收合同 |
| [design/00-design-system.md](design/00-design-system.md) | 原生 SwiftUI 视觉、交互、响应式与辅助功能合同 |
| [engineering/00-architecture.md](engineering/00-architecture.md) | 模块、数据流、执行与持久化边界 |
| [engineering/01-decisions.md](engineering/01-decisions.md) | 仍然生效的关键工程决策及重新评估条件 |
| [security/00-security-policy.md](security/00-security-policy.md) | Secret、trust、命令、进程、文件和运行时安全边界 |
| [qa/00-verification.md](qa/00-verification.md) | 标准验证命令、受控集成前提和当前验证基线 |

## 状态标签

- `Implemented`：代码已经存在，但不能单独证明质量门已通过。
- `Verified`：实现已通过文档中列出的自动化或受控验证。
- `Planned`：只有明确意图或验收合同，不表示当前可用。

状态事实优先级为：当前源码与配置 → 测试和命令执行结果 → 本目录权威文档 → Git 历史。文档与代码冲突时，先核对真实调用链和验证结果，再更新文档。

## 当前基线

以下能力当前为 `Verified`：

- Host CRUD、Encrypted Credential Vault、三种 SSH authentication、Known Host Verification、Remote Probe、Last-Known 和 Audit。
- Remote Command、Command Snippets 与单前台 Interactive SSH Terminal。
- Remote Docker/Compose typed read 和 mutation。
- Apple `container` discovery、version/update plan、system、containers、images、volumes、networks、registries、History 和 Diagnostics。
- System/Light/Dark、English/简体中文、响应式 workspace、共享状态/复核 surface 与关键辅助功能路径。
- 独立 Swift Observation feature owner、保留式刷新、比例化确认、非阻塞 feature notice 与 75ms 流式展示合并。

精确合同分别由 requirements、architecture、security 和 verification 文档负责；本页不重复实现细节。

## 历史资料策略

已完成 Gate 的逐步计划、单次 session prompt、React/Vite 参考原型、概念截图和逐 Gate QA 报告不再作为当前文档维护。仍有效的合同、决策理由和验证边界已经合并到本目录的权威文档。

需要追溯具体实现批次、旧证据或删除前原文时，使用 Git 历史。Git 历史是历史审计来源，不是当前产品状态入口。

## 维护规则

- 每项事实只保留一个 owner；其他文档链接到 owner，不复制长段合同。
- 行为、信任边界或持久化变化必须同步 requirements、architecture、security 和 verification 中受影响的 owner。
- 跨模块且难以逆转的选择写入 [engineering/01-decisions.md](engineering/01-decisions.md)。
- 当前验证结果只能在真实命令通过后更新；不得把 `Implemented` 写成 `Verified`。
- 所有 Markdown 相对链接和反引号中的仓库路径都必须可解析。
- Apple `container` 外部 CLI、安装与更新事实在相关开发前重新核对官方来源；不要把本仓库历史记录当成永久外部事实。
