# Capsule 路线图

状态：Active
最后更新：2026-07-19
职责：区分已交付基线、1.0 发布工作和明确不进入近期范围的事项。

## 已交付基线

以下产品线已经实现并通过当前质量门：

| 产品线 | 状态 | 当前边界 |
|---|---|---|
| Host 与 SSH 基座 | Verified | CRUD、Vault、Known Host、Remote Probe、Last-Known、Audit |
| Remote Command | Verified | 单 Host、bounded output、typed Snippet、单步 proportional confirmation |
| Interactive Terminal | Verified | 单前台 SSH PTY、offline emulator、paste/resize/cleanup |
| Remote Docker/Compose read | Verified | SSH transport、typed discovery/read、runtime-only snapshots |
| Remote Docker/Compose mutation | Verified | immutable plan、proportional confirmation、drift、truth refresh |
| Apple `container` version management | Verified | discovery、official metadata、plan/handoff、post-truth |
| Local Runtime resources | Verified | system、container、image、volume、network、registry |
| Local Runtime support | Verified | History、Diagnostics、presets、menu/handoff |
| Native workbench | Verified | focused feature owners、retained refresh、inline notice/activity、stream coalescing；当前构建 20 次刷新 p95 25.09ms、导航 p95 80.26ms |

Gate 0–8 的交付历史已经合并为上述产品基线。具体当前合同由 [requirements](02-requirements.md)、[architecture](../engineering/00-architecture.md)、[security](../security/00-security-policy.md) 和 [verification](../qa/00-verification.md) 负责。

## 1.0 发布工作

以下事项为 `Planned`，不表示当前已经完成：

### 分发

- Developer ID signing、notarization 和可重复的 release artifact。
- 明确支持的 macOS、architecture、Docker/Compose 与 Apple `container` version matrix。
- 发布说明、安装/升级/卸载路径和已知限制。

### 产品收口

- 对当前所有 destructive action 完成最终文案、恢复建议和可访问性复核。
- 明确哪些 Local Runtime 与 Remote Docker 操作进入 1.0 支持范围。
- 用当前发布候选重复完整 non-destructive release matrix 和授权的 controlled integration matrix。

### 运营与支持

- 版本化 diagnostics schema 和用户可执行的故障报告流程。
- 依赖、license、terminal resource checksum 和 external CLI compatibility 审计。
- 为 Apple `container` 官方安装/update surface 的变化建立发布前重新核对清单。

## 1.0 质量门

- 所有公开能力都有 `Implemented` / `Verified` / `Planned` 明确状态。
- 所有 mutation 都有 preview；标准/elevated 操作用最终按钮确认，不可逆/数据丢失操作增加 target identity proof，并始终保留 Core confirmation 和 drift check。
- 20 次受控常用交互测量记录 p50/p95，刷新期间不清空已显示 truth，高频 stream 不按每个 chunk 发布 UI。
- 所有 terminal outcome 都来自 fresh truth 或显式 unconfirmed/unknown 状态。
- 没有已知 secret persistence、silent success、跨 Host/target 执行或 cleanup leak。
- Release app 通过 unit、build、policy scan、package、plist、codesign、isolated launch 和授权的 integration matrix。

## 暂不进入近期范围

- Kubernetes、Docker Swarm、企业 RBAC、team accounts、cloud sync。
- Extension/plug-in system、内置 registry、policy engine。
- 后台静默 install/update、无确认批量 mutation。
- 通用任意本机命令 runner、Docker API compatibility layer。
- SFTP 双栏文件管理；当前仓库没有对应实现或已批准的近期需求。
