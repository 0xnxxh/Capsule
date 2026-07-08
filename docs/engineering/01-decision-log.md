# 决策日志

状态：Draft  
最后更新：2026-07-08

## 使用规则

这里记录尚未升级为 ADR 的工程决策。

格式：

```md
## D-YYYYMMDD-短标题

状态：Proposed / Accepted / Superseded

背景：
- ...

选择：
- ...

影响：
- ...

升级 ADR 条件：
- ...
```

## D-20260708-direct-download-first

状态：Accepted

背景：

- Hostlight 的 MVP-0 需要 SSH、known_hosts、Keychain、可能的 ssh-agent、`~/.ssh/config` import、本地文件访问等能力。
- Mac App Store 沙盒会影响这些能力，需要单独验证。

选择：

- MVP-0 以官网直接下载版本为目标。
- Mac App Store 不作为 MVP-0 发布阻塞项。
- App Store 能力差异后续用 distribution capability matrix 管理。

影响：

- MVP-0 可以先验证核心本地工作台价值。
- App Store 版本的功能降级、授权流程和文案不能临时补，需要单独 gate。

升级 ADR 条件：

- 创建实际分发流水线。
- 决定是否支持 App Store 版本。

## D-20260708-mvp0-safe-host-visibility

状态：Accepted

背景：

- 原 P0 同时覆盖 Host CRUD、SSH、Known Host Verification、Status、Docker、SFTP、Command Snippets、Terminal、Audit 和本地存储，作为单批次风险过高。

选择：

- MVP-0 收敛为 Safe Host Visibility。
- Docker、SFTP、Command Snippets、Terminal depth 后置到 feature gates。

影响：

- 首次开发闭环更小。
- 每个远程动作类型可以先补足安全、设计、工程和 QA 证据再实现。

升级 ADR 条件：

- 代码里出现 feature flag、模块拆分或发布通道绑定。
