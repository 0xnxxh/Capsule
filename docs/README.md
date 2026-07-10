# Hostlight 文档中心

状态：Draft  
最后更新：2026-07-08

## 目标

`docs/` 是 Hostlight 后续开发的产品、设计、工程、安全、测试和进度追踪入口。

Hostlight 是 macOS 原生 SSH 服务器工作台。它以 SSH 作为信任边界，把 Host 管理、健康状态、Docker、SFTP、快捷命令、终端和审计记录组织成一个本地优先的桌面工具。

凭据边界：Hostlight 不使用 Apple Keychain。MVP-0 使用由用户 master password 解锁的本地 Encrypted Credential Vault，并必须支持 password、private key、private key + passphrase 三种 SSH authentication。

当前仓库尚未包含应用代码，因此文档先承担三件事：

1. 锁定产品范围和术语，避免开发时反复重开方向讨论。
2. 拆出 MVP-0 和后续功能门禁，避免把完整 P0 当成单个开发批次。
3. 提供可持续追踪的任务、验收和 ADR 结构。

## 阅读顺序

1. `docs/CONTEXT.md`：术语表和产品边界。
2. `docs/product/00-product-brief.md`：产品定位、用户、非目标。
3. `docs/product/01-roadmap.md`：MVP-0、后续门禁和里程碑。
4. `docs/engineering/00-architecture.md`：工程边界和待定技术决策。
5. `docs/security/00-security-policy.md`：凭据、远程动作、审计和隐私约束。
6. `docs/qa/00-verification.md`：验收矩阵和发布证据。
7. `docs/PLAN.md` 与 `docs/TASKS.md`：当前执行计划和进度追踪。

## 目录结构

```text
docs/
├── README.md
├── CONTEXT.md
├── PLAN.md
├── TASKS.md
├── product/
│   ├── 00-product-brief.md
│   ├── 01-roadmap.md
│   └── 02-requirements.md
├── design/
│   └── 00-design-system.md
├── engineering/
│   ├── 00-architecture.md
│   └── 01-decision-log.md
├── security/
│   └── 00-security-policy.md
├── qa/
│   └── 00-verification.md
└── adr/
    └── README.md
```

## 文档维护规则

- 产品事实优先写入 `docs/product/`，不要塞进 `docs/PLAN.md`。
- 实现选择先写 `docs/engineering/01-decision-log.md`，达到不可逆或跨模块影响时再升级为 ADR。
- 新功能进入开发前，必须在 `docs/product/01-roadmap.md` 中有门禁状态，并在 `docs/qa/00-verification.md` 中有验收证据位置。
- 远程命令、凭据、文件覆盖、Docker 权限、审计和隐私相关改动，必须同步检查 `docs/security/00-security-policy.md`。
- 当前任务进度只写 `docs/TASKS.md`；长期方向只写 `docs/PLAN.md`。
