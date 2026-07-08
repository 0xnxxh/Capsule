# 任务追踪

## 当前任务：Hostlight MVP-0 正式开发落地

开始时间：2026-07-08  
状态：Ready for Development  
负责人：研发 agent team  
总控文档：`docs/PLAN.md`

## 工作规则

- 每开始一个任务，将状态从 `[ ]` 改为 `[~]`。
- 完成后改为 `[x]`，并在任务下方补充验证命令、证据文件或阻塞原因。
- 阻塞任务标记为 `[!]`，必须写清阻塞条件、已尝试动作和下一步。
- 每个阶段结束前更新 `docs/qa/00-verification.md` 的证据位置。
- 涉及安全、凭据、远程命令、审计、隐私的改动，同步检查 `docs/security/00-security-policy.md`。
- 重大技术决策先写 `docs/engineering/01-decision-log.md`，必要时升级到 `docs/adr/`。

状态标记：

- `[ ]` Todo
- `[~]` In Progress
- `[x]` Done
- `[!]` Blocked

## Phase 0：接手与基线确认

目标：确认仓库事实、约束和初始开发路线。

- [ ] 读取核心文档：`docs/README.md`、`docs/CONTEXT.md`、`docs/product/01-roadmap.md`、`docs/engineering/00-architecture.md`、`docs/security/00-security-policy.md`、`docs/qa/00-verification.md`。
  - 证据：
- [ ] 检查仓库状态和文件清单。
  - 命令：`git status --short`
  - 命令：`find . -maxdepth 3 -type f -not -path './.git/*' | sort`
  - 证据：
- [ ] 确认是否已有 app 代码、构建系统或隐藏项目配置。
  - 结论：
- [ ] 确认 macOS 技术路线和项目初始化方式。
  - 结论：
- [ ] 记录 Phase 0 阻塞、假设和下一阶段入口条件。
  - 证据：

出口标准：

- 当前仓库事实明确。
- 技术路线有可执行结论。
- 未提交变更和用户既有改动已识别。

## Phase 1：项目骨架与验证命令

目标：创建可运行、可测试、可持续开发的 macOS app 骨架。

- [ ] 初始化 macOS app 工程。
  - 允许修改：
  - 验证：
- [ ] 创建 app target 和 test target。
  - 验证：
- [ ] 建立基础三栏 UI shell 空状态。
  - 验证：
- [ ] 建立模块目录：UI、domain、storage、security、remote ops、audit、testing fixtures。
  - 验证：
- [ ] 记录 build/test/lint/typecheck 命令。
  - Build：
  - Test：
  - Lint/typecheck：
- [ ] 确保 app 首次启动不依赖真实远端 Host。
  - 验证：

出口标准：

- App 可以 build。
- 基础测试可以运行。
- 空状态 UI 可以打开。
- 验证命令已记录。

## Phase 2：安全和数据基座

目标：先建立本地数据、安全和审计基础，再接远程能力。

- [ ] 定义 Host 模型。
  - 验证：
- [ ] 定义 CredentialRef 模型。
  - 验证：
- [ ] 定义 HostSnapshot 模型。
  - 验证：
- [ ] 定义 AuditRecord 模型。
  - 验证：
- [ ] 实现本地 metadata 存储。
  - 验证：
- [ ] 接入 Keychain 或批准凭据源。
  - 验证：
- [ ] 确保业务数据库不保存 secret。
  - 验证：
- [ ] 实现 Audit Service append/query。
  - 验证：
- [ ] 实现 Audit redaction 基础规则。
  - 验证：
- [ ] 为 credential lifecycle 写测试。
  - 验证：
- [ ] 为 AuditRecord 写入和查询写测试。
  - 验证：
- [ ] 记录 local store、Keychain、migration 的 decision log 或 ADR 判断。
  - 文件：

出口标准：

- Secret 不出现在业务存储或 debug log。
- AuditRecord 可写入、查询、展示。
- 删除 Host 与 Credential Reference 行为明确。

## Phase 3：SSH spike 与 Known Host Verification

目标：证明并落地 SSH 基础能力。

- [ ] 列出候选 SSH/SFTP library 和选择标准。
  - 文件：
- [ ] 验证 SSH key auth。
  - 证据：
- [ ] 验证 password auth。
  - 证据：
- [ ] 验证 passphrase 支持。
  - 证据：
- [ ] 验证 ssh-agent 支持。
  - 证据：
- [ ] 验证 timeout、cancellation、keepalive。
  - 证据：
- [ ] 实现连接失败阶段分类：DNS、TCP、handshake、auth、known-hosts。
  - 验证：
- [ ] 实现 Known Host first-use accept。
  - 验证：
- [ ] 实现 Known Host first-use reject。
  - 验证：
- [ ] 实现 Known Host changed 阻断路径。
  - 验证：
- [ ] 为 Known Host Verification 写测试或手动验收记录。
  - 证据：
- [ ] 将 library 选择和限制写入 decision log；必要时创建 ADR。
  - 文件：

出口标准：

- 至少一条 auth 路径稳定可用。
- known host first-use、reject、changed-key 都可复现。
- 连接失败不会被伪装为正常。

## Phase 4：Remote Probe 与 Host Snapshot

目标：实现只读、可审计、可失败的状态采集。

- [ ] 定义 MVP-0 allowlisted probe commands。
  - 文件：
- [ ] 为每个 probe 定义 timeout、parser、captured fields、redaction、raw-output retention。
  - 文件：
- [ ] 实现 Remote Probe Runner。
  - 验证：
- [ ] 实现 latency 和 reachability 采集。
  - 验证：
- [ ] 实现基础 CPU/memory/disk 采集或 unknown fallback with reason。
  - 验证：
- [ ] 实现 HostSnapshot 保存。
  - 验证：
- [ ] 实现 Last-Known View 数据读取。
  - 验证：
- [ ] 实现 probe timeout、parse failure、permission denied、offline 错误分类。
  - 验证：
- [ ] 确保 probe start/success/failure 写 AuditRecord。
  - 验证：
- [ ] 为 Remote Probe parser 写 fixture tests。
  - 验证：

出口标准：

- Probe 只执行 allowlisted read-only commands。
- unknown 状态有原因。
- Last-Known View 可用。
- AuditRecord 覆盖 probe 生命周期。

## Phase 5：MVP-0 UI 工作台

目标：完成用户可用的 Safe Host Visibility 主链路。

- [ ] 实现三栏布局：Sidebar、Host List、Host Detail。
  - 验证：
- [ ] 实现 Add Host。
  - 验证：
- [ ] 实现 Edit Host。
  - 验证：
- [ ] 实现 Delete Host。
  - 验证：
- [ ] 实现 Host List health row。
  - 验证：
- [ ] 实现 Host Detail Overview。
  - 验证：
- [ ] 实现 Refresh current Host。
  - 验证：
- [ ] 实现 offline Last-Known View UI。
  - 验证：
- [ ] 实现 Settings 入口。
  - 验证：
- [ ] 实现 Audit Log 列表。
  - 验证：
- [ ] 实现 Audit Log detail。
  - 验证：
- [ ] 实现空状态、错误状态、loading 状态。
  - 验证：
- [ ] 按 `docs/design/00-design-system.md` 做 UI QA。
  - 证据：

出口标准：

- 用户可以添加 2 台 Host。
- 用户可以刷新单台 Host 状态。
- 用户可以查看 Audit Log。
- UI 不依赖后续 Docker、SFTP、Command Snippet、Terminal 功能。

## Phase 6：QA、硬化与发布证据

目标：把 MVP-0 从“能跑”推进到“可交付”。

- [ ] 更新 `docs/qa/00-verification.md` MVP-0 验收矩阵证据位置。
  - 文件：
- [ ] 运行 build。
  - 命令：
  - 结果：
- [ ] 运行 tests。
  - 命令：
  - 结果：
- [ ] 运行 lint/typecheck。
  - 命令：
  - 结果：
- [ ] 手动验收 add Host 主链路。
  - 证据：
- [ ] 手动验收 SSH connection 和 Known Host Verification。
  - 证据：
- [ ] 手动验收 Remote Probe 和 Host Snapshot。
  - 证据：
- [ ] 手动验收 offline Last-Known View。
  - 证据：
- [ ] 手动验收 Audit Log。
  - 证据：
- [ ] 检查 secret 不在业务数据库、日志、测试 fixture 或 git diff 中。
  - 证据：
- [ ] 复查 `git diff`，确认无无关改动。
  - 命令：`git diff --stat`
  - 证据：
- [ ] 写入 release evidence。
  - 文件：

出口标准：

- MVP-0 验收矩阵有证据。
- 构建和测试结果明确。
- 已知问题、风险和发布结论已记录。

## Phase 7：后续 Feature Gates

目标：MVP-0 后按门禁扩展。

### Gate 1：Host Overview hardening

- [ ] Probe command contracts 完整化。
- [ ] 背景刷新和并发策略。
- [ ] 20 Host 性能验收。
- [ ] Host row 视觉和错误状态硬化。

### Gate 2：Docker Management

- [ ] Docker permission policy 细化。
- [ ] Docker command contracts。
- [ ] Container list。
- [ ] Logs。
- [ ] Inspect。
- [ ] Start/stop/restart。
- [ ] Post-action refresh。
- [ ] AuditRecord。

### Gate 3：Basic SFTP

- [ ] SFTP browse。
- [ ] Upload。
- [ ] Download。
- [ ] Cancel/retry。
- [ ] Conflict modal。
- [ ] Permission/disk/path error taxonomy。
- [ ] AuditRecord。

### Gate 4：SFTP Resume

- [ ] pause resume spike。
- [ ] reconnect resume spike。
- [ ] app restart resume spike。
- [ ] byte-accurate verification。

### Gate 5：Command Snippets

- [ ] Snippet model。
- [ ] Variables。
- [ ] Risk levels。
- [ ] Environment restrictions。
- [ ] Confirmation。
- [ ] Timeout/cancellation。
- [ ] Command Block output。
- [ ] AuditRecord。

### Gate 6：Terminal Workflow

- [ ] External terminal handoff。
- [ ] Embedded terminal spike。
- [ ] Paste safety。
- [ ] Tabs/splits。
- [ ] Keepalive/reconnect。

### Gate 7：SSH Config Import

- [ ] Supported directives。
- [ ] Unsupported warnings。
- [ ] Duplicate merge rules。
- [ ] Sandbox/file access behavior。

### Gate 8：App Store Matrix

- [ ] ssh-agent behavior。
- [ ] known_hosts behavior。
- [ ] `~/.ssh/config` access。
- [ ] local shell behavior。
- [ ] file access consent。
- [ ] capability downgrade copy。

## Agent Handoff Notes

主 agent 必须保留：

- 范围裁剪。
- 跨模块技术决策。
- 安全和隐私判断。
- ADR 创建。
- 最终验收。
- 提交前 diff 复查。

可委派给只读 agent：

- SSH/SFTP library 能力扫描。
- macOS Keychain 文档和最小复现。
- UI QA 截图审查。
- QA 矩阵覆盖检查。

可委派给实现 agent：

- UI shell。
- Storage 和 Audit 基座。
- Remote Probe parser。
- 单元测试补齐。

禁止：

- 多个 agent 同时写同一文件。
- 子 agent 自行决定删除文件、改安全策略、改发布范围。
- 用 mock success 代替真实失败处理。
- 为后续 Gate 提前引入未请求的大型抽象。

## Review

完成情况：

- 待研发执行后回填。

遗留问题：

- 当前还没有 app 代码和构建系统。
- SSH/SFTP library、Keychain strategy、local store、distribution pipeline 均未技术定案。
- 外部竞品资料未重新验证，不作为最新市场证据。

后续建议：

- 先做 Phase 0 和 Phase 1，避免在没有可运行 app 骨架时深入功能实现。
- Phase 2 前不要接入真实远端命令。
- Phase 3 的 SSH 选择一旦影响持久化或跨模块接口，应立即升级 ADR。
