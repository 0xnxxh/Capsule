# 方案

状态：Active  
开始时间：2026-07-08  
目标读者：研发 agent team、项目 owner、后续接手的 Codex goal  
当前目标：把 Hostlight 从文档仓库推进到可运行、可验证、可发布的 macOS MVP-0，并为后续功能门禁保留清晰路径。

## 目标

- 落地一个 macOS 原生 Hostlight MVP-0：Safe Host Visibility。
- 建立可维护的 Swift/macOS 项目骨架、测试策略、CI 或本地验证命令。
- 完成 Host CRUD、Encrypted Credential Vault、Credential Reference、三种必需 SSH authentication、Known Host Verification、Remote Probe、Host Snapshot、Last-Known View、Audit Record 和基础三栏 UI。
- 保持 SSH-first、本地优先、安全可审计，不引入 silent fallback、mock success 或未验证的兼容层。
- 将 Docker、SFTP、Command Snippets、Terminal depth、SSH config import、App Store matrix 作为后续 feature gates 管理。

## 成功定义

MVP-0 完成时必须满足：

- 用户可以添加至少 2 台 Host。
- 用户可以完成 SSH trust first-use 验证，并在 changed-key 场景看到阻断警告。
- 用户可以采集 Linux Host 的只读 Host Snapshot。
- Host List 可以显示在线状态、延迟、基础健康指标、unknown 状态和最后刷新时间。
- 断网或 Host 不可达时，Host Detail 可以展示 Last-Known View。
- Audit Log 可以查看 MVP-0 关键事件。
- Password、private key、private-key passphrase 和 Vault master password 不写入业务数据库；业务层只保存 Credential Reference。
- 不使用 Apple Keychain；Vault 由用户 master password 解锁，app 重启后重新锁定。
- Password、private key、private key + passphrase 三种 SSH authentication 全部真实可用。
- 默认不上传 hostname、IP、username、command output、remote path、local path、credential material、raw probe output。
- 受影响测试、lint/typecheck/build 已执行，失败项被修复或明确记录为阻塞。

## 项目边界

包含：

- macOS app 项目初始化。
- 本地数据模型和持久化边界。
- 应用自有 Encrypted Credential Vault：创建、解锁、锁定、change master password、credential lifecycle。
- SSH library spike 和落地。
- Known Host Verification。
- Read-only Remote Probe 和 Host Snapshot。
- Audit Record 写入、展示和基本过滤。
- 三栏 UI：Sidebar、Host List、Host Detail Overview、Settings 入口、Audit Log 入口。
- QA 验收证据更新到 `docs/qa/00-verification.md`。
- 必要 ADR 或 decision log 更新。

不包含：

- Docker Actions。
- SFTP Transfer Job queue。
- Command Snippets。
- Embedded Terminal tabs/splits。
- `~/.ssh/config` import。
- iCloud sync、Team Vault、Jump host、Port forwarding。
- App Store 提交。
- 外部竞品重新调研。

## 关键文档

- `docs/README.md`：文档入口和维护规则。
- `docs/CONTEXT.md`：术语和产品边界。
- `docs/product/00-product-brief.md`：产品定位。
- `docs/product/01-roadmap.md`：MVP-0、后续 gates 和 P1/P2。
- `docs/product/02-requirements.md`：用户故事、概念数据模型、错误分类。
- `docs/design/00-design-system.md`：macOS 三栏工作台设计规则。
- `docs/engineering/00-architecture.md`：模块边界和 remote operation pipeline。
- `docs/engineering/01-decision-log.md`：尚未升级 ADR 的工程决策。
- `docs/security/00-security-policy.md`：凭据、Remote Probe、Remote Action、Audit、隐私策略。
- `docs/qa/00-verification.md`：验收矩阵和发布证据模板。
- `docs/TASKS.md`：正式开发任务清单和进度追踪。

## 执行阶段

### Phase 0：接手与基线确认

目标：确认当前仓库事实、开发环境、约束和初始风险。

步骤：

1. 读取 `docs/README.md`、`docs/CONTEXT.md`、`docs/product/01-roadmap.md`、`docs/engineering/00-architecture.md`、`docs/security/00-security-policy.md`、`docs/qa/00-verification.md`。
2. 检查仓库是否已有代码、构建系统、隐藏配置或用户未提交变更。
3. 确认 macOS 技术路线为纯 SwiftUI UI，不使用 AppKit escape hatch。
4. 确认凭据路线为 Hostlight Encrypted Credential Vault，不使用 Apple Keychain。
5. 更新 `docs/TASKS.md` 的当前状态。

验证：

- `git status --short` 已检查。
- 文件清单已检查。
- 当前开发路线和阻塞写入 `docs/TASKS.md`。

### Phase 1：项目骨架与验证命令

目标：创建可运行、可测试、可持续迭代的 macOS app 骨架。

步骤：

1. 初始化 macOS app 工程，保持 repo 风格和最小依赖。
2. 建立 app target、test target、基础 UI shell 和本地运行命令。
3. 添加基础 lint/typecheck/build/test 命令记录。
4. 建立模块目录：UI、domain model、storage、security、remote ops、audit、testing fixtures。
5. 保证首次 app 启动不依赖真实远端 Host。

验证：

- App 可以在本机 build。
- 基础测试可运行。
- 空状态 UI 可打开。
- 验证命令记录在 `docs/TASKS.md`。

### Phase 2：安全和数据基座

目标：先建立安全边界，再接远程能力。

步骤：

1. 定义 Host、CredentialRef、CredentialVault metadata、HostSnapshot、AuditRecord 的代码模型。
2. 实现本地 metadata 存储，明确迁移和删除边界。
3. 完成 Encrypted Credential Vault spike，确定成熟密码学库、KDF、authenticated encryption、版本化格式、原子写入和损坏检测。
4. 实现 Vault create/unlock/lock/change-master-password 和 credential add/update/delete；禁止业务数据库保存 secret。
5. 实现 Audit Service：append、query、display-ready redaction。
6. 为 Vault、credential lifecycle 和 audit 写单元测试。
7. 更新 `docs/adr/0001-encrypted-credential-vault.md`，固化经验证的库、算法参数和迁移策略；必要时补 local store ADR。

验证：

- Password、private key、passphrase、master password 和可复用派生密钥不出现在业务存储或 debug log。
- App 重启后 Vault 为 locked；正确 master password 可解锁，错误密码不能修改原 Vault。
- Audit Record 可写入和查询。
- 删除 Host 与 Credential Reference 行为有测试覆盖。

### Phase 3：SSH spike 与 Known Host Verification

目标：证明并落地 SSH 基础能力。

步骤：

1. 对候选 SSH/SFTP library 做 spike。
2. 分别验证 password、未加密 private key、passphrase-protected private key、timeout、cancellation、keepalive。
3. 实现 Known Host first-use accept/reject。
4. 实现 Known Host changed 阻断路径。
5. 将 library 选择、限制和未覆盖能力写入 `docs/engineering/01-decision-log.md`，必要时升级 ADR。

验证：

- Password、private key、private key + passphrase 三条 auth 路径都可稳定连接。
- first-use、reject、changed-key 均有可复现测试或手动验收记录。
- 连接失败能区分 DNS、TCP、handshake、auth、known-hosts。

### Phase 4：Remote Probe 与 Host Snapshot

目标：实现只读、可审计、可失败的状态采集。

步骤：

1. 定义 MVP-0 allowlisted probe commands。
2. 为每个 probe 定义 timeout、parser、captured fields、redaction、raw-output retention。
3. 实现 Remote Probe Runner。
4. 实现 Host Snapshot 保存和 unknown 状态。
5. 实现 Last-Known View 数据读取。
6. 为 parse failure、timeout、permission denied、offline 写测试。

验证：

- Probe 不执行改变远端状态的命令。
- Probe start/success/failure 全部写 Audit Record。
- 解析失败显示 unknown 和原因。
- Last-Known View 可在离线时展示。

### Phase 5：MVP-0 UI 工作台

目标：让用户能完成 Safe Host Visibility 主链路。

步骤：

1. 实现三栏布局：Sidebar、Host List、Host Detail。
2. 实现 Add/Edit/Delete Host，并提供三种 SSH credential 类型与 Vault unlock flow。
3. 实现 Settings 入口和基础偏好占位。
4. 实现 Audit Log 列表和详情。
5. 实现 Host Detail Overview：当前状态、Last-Known View、错误原因、刷新动作。
6. 按 `docs/design/00-design-system.md` 校验信息密度、状态颜色、固定尺寸和 macOS 桌面习惯。

验证：

- 用户可以添加 2 台 Host 并看到列表。
- 用户可以刷新单台 Host。
- 用户可以查看 Audit Log。
- 空状态、错误状态、offline 状态都有明确 UI。

### Phase 6：QA、硬化与发布证据

目标：让 MVP-0 达到可交付标准。

步骤：

1. 补齐 `docs/qa/00-verification.md` 中 MVP-0 证据位置。
2. 运行 build、tests、lint/typecheck。
3. 手动验收主链路：add Host、connect、known host、probe、offline、audit。
4. 检查安全约束：Vault、master password、secret、logs、redaction、privacy defaults。
5. 记录 known issues、风险和发布结论。

验证：

- `docs/qa/00-verification.md` 有实际证据。
- `docs/TASKS.md` 标记 MVP-0 任务完成或阻塞。
- `git diff` 经复查，无无关文件和敏感信息。

### Phase 7：后续 feature gates

目标：MVP-0 后按 gate 扩展，而不是直接堆功能。

顺序：

1. Host Overview hardening。
2. Docker Management。
3. Basic SFTP。
4. SFTP Resume。
5. Command Snippets。
6. Terminal Workflow。
7. SSH Config Import。
8. App Store Matrix。

每个 gate 进入开发前必须补齐：

- Product acceptance。
- Design states。
- Security policy。
- Engineering contract。
- Tests and release evidence。
- Decision log 或 ADR。

## Agent Team 分工建议

主 agent：

- 保持范围裁剪、最终技术判断、跨模块修改、提交和发布证据。
- 维护 `docs/PLAN.md`、`docs/TASKS.md`、ADR 和 QA 证据。

只读 research/spike agent：

- SSH/SFTP library 调研和最小复现。
- Encrypted Credential Vault 密码学库、文件格式、重加密和损坏恢复验证。
- Terminal component 后续 spike。

实现 agent：

- UI shell 和 Host CRUD。
- Storage/audit/security 基座。
- Remote Probe pipeline。

QA agent：

- 验收矩阵、测试环境、失败场景、手动回归。

约束：

- 多 agent 不同时写同一文件或同一模块。
- 主 agent 保留生产、安全、删除、提交和 ADR 决策权。
- 子任务必须有输入、输出、验证命令和允许修改范围。

## 风险与回滚

风险：

- 当前没有代码，首次项目骨架可能暴露 Swift/Xcode/SPM 路线选择问题。
- SSH/SFTP library 能力可能无法同时满足 auth、known_hosts、agent、SFTP、cancellation。
- Vault 文件访问、sandbox、ssh-agent、`~/.ssh/config` 在直发和 App Store 下能力不同。
- Remote Probe 可能采集敏感信息，必须先限定 commands 和 captured fields。
- 终端、Docker、SFTP resume 成本高，不进入 MVP-0。

回滚：

- 任一阶段只提交可独立回滚的最小改动。
- 技术选择错误时用 ADR/decision log 记录替代方案和迁移步骤。
- 远程能力失败时保持本地 app shell、Host metadata、Audit 基座可运行。
- 不使用 silent fallback 或 mock success 掩盖失败。

## 验证总表

- 仓库事实：`git status --short`、`find . -maxdepth 3 -type f`。
- 构建：记录实际 build 命令和结果。
- 测试：记录实际 test 命令和结果。
- 安全：检查 Vault、master password、secret、logs、redaction、privacy defaults。
- UI：检查空状态、错误状态、offline、known host flows。
- 文档：更新 `docs/TASKS.md`、`docs/qa/00-verification.md`、`docs/engineering/01-decision-log.md`，必要时新增 ADR。
