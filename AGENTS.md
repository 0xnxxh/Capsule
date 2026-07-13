# AGENTS.md
|IMPORTANT:仓库文件、运行时指令、代码、测试和日志优先于记忆；先检索再判断，禁止想当然。
|Scope:覆盖全仓；更近 `AGENTS.md` 可覆盖；system/developer/当前用户指令优先。
|Language:用户输出默认简体中文；工具/模型交互默认英文；标识符、命令、路径保留原文。
|Canary:普通自然语言最终答复以 `Over!` 结尾；JSON/schema/仅代码/仅路径/精确文本或禁止额外内容时省略。
|Runtime:以当前 sandbox/approval/tool 状态为准，本地配置只作参考。

|项目:Capsule|macOS 15+|Swift 6|SwiftPM|`CapsuleCore` library + `Capsule` executable + controlled fixture。
|入口:`Package.swift`|`Sources/CapsuleApp/CapsuleApp.swift`|`Sources/CapsuleCore/`|`Tests/{CapsuleCoreTests,CapsuleAppTests,Integration}`。
|文档:`docs/README.md`→术语 `docs/CONTEXT.md`→产品 `docs/product/`→设计 `docs/design/00-design-system.md`→架构/决策 `docs/engineering/`→安全 `docs/security/00-security-policy.md`→验证 `docs/qa/00-verification.md`。
|状态:`Implemented`=代码存在|`Verified`=质量门通过|`Planned`=意图；历史 Gate/旧原型只从 Git 追溯。

|架构:View→`@MainActor AppModel`→Coordinator/Service/Adapter→SSH/local process→typed truth；View 不长期持 secret、不拼 shell、不解析 raw payload、不写持久化。
|边界:Remote Probe/Command、SSH PTY、Remote Docker/Compose、Local Apple `container` 使用独立 typed owner；禁止万能 runner。
|Truth:Host metadata/Vault 可持久化；Docker/Local resources 默认 runtime-only，携带 target/`sampledAt`/CLI-capability/stale-error；禁止 optimistic mutation。
|Persistence:默认 `~/Library/Application Support/Capsule`，验证用 `CAPSULE_DATA_DIR`；staged validation + atomic replacement，失败保持旧状态。

|Workflow:分析→计划→执行→验证；复杂/跨模块/删除任务维护单一 `in_progress` 计划；关键歧义显式，可从仓库查明的事实不反问。
|Scope:最小闭环；改动回指需求；超过 5 文件先审查范围/验证边界；禁止顺手重构、未请求兼容层/依赖/文档。
|Search:优先 `rg`/`rg --files`；改路径/值/schema/helper 前搜索定义与消费者；跨 3+ 层读 cross-layer guide。
|Edit:手工修改用 `apply_patch`；保留用户改动；二进制删除仅在批准范围明确且补丁工具不支持时使用精确命令。
|Git:禁止 restore/stash/checkout/worktree/历史改写；未要求不提交/推送；提交前复查 diff、测试、secret。

|构建:`scripts/build.sh [--clean]`|单测 `scripts/test.sh`|局部 `swift test --filter <TestCase>`。
|发布:`scripts/verify.sh`=policy scan→unit→clean build→package→plist→codesign→isolated launch。
|运行:`scripts/launch.sh [run|--rebuild|--debug|--logs|--telemetry|--verify]`；默认复用现有 bundle，`--rebuild` 先重新打包。
|集成:先读 QA 文档并运行 `scripts/test-integration.sh --help`；必须显式 mode、无参数 fail closed；真实 runtime/Keychain/SSH/Docker 仅在受控前提与必要授权下运行。
|脚本:`scripts/integration/` helpers 保持各自 service/Keychain/inventory/cleanup，禁止合并不同安全模型。

|Swift:strict concurrency；共享可变状态优先 actor，UI 限 `@MainActor`，跨边界保持 `Sendable`；禁止无证明 `@unchecked Sendable`。
|Code:ASCII 标识符|小函数|低嵌套|显式生命周期|无 silent fallback/mock success|typed 可观察错误|匹配现有风格。
|SSH:dispatch 前重验 Host/Credential/Known Host；timeout/cancel 等待 owned cleanup；late result 不覆盖 winner。
|Command/Terminal:preview=request；output bounded 且分离；start Audit 失败阻止 dispatch；PTY 与 exec 分离；transcript/secret 不持久化。
|Docker:adapter 拥有 version/capability/parser/rendering；禁 UI 拼命令、TCP API、sudo/chmod/group workaround；mutation=plan→confirm→drift→execute→truth。
|LocalProcess:absolute executable + argv + allowlisted env + bounded output/timeout；禁 shell/PATH launcher/完整环境/generic stdin/PTY；registry 仅专用 stdin runner。
|Outcome:exit 0/cancel 不自动等于 verified/rollback；无法确认时返回 unconfirmed/partial/unknown。

|Secrets:credential/master password/private key/passphrase/registry token/Vault payload 禁止进入 metadata、Audit、History、日志、Diagnostics、fixture、源码或 diff；无 Keychain/`ssh-agent` silent fallback。
|Registry:Apple CLI Keychain 独占 registry secret；Capsule 不读取/枚举/复制，只做一次性 child stdin handoff。
|Files:数据目录/文件 `0700`/`0600`；restore 先验 schema/envelope/KDF/UUID/kind 后原子替换；失败无空库/旧路径 fallback/部分提交。
|UIBridge:AppKit 限 `Sources/CapsuleApp/{CapsuleApp,TerminalView,TerminalSystemHandoff}.swift`；WebKit owner=`TerminalEmulatorAdapter.swift`；扩展需同步 policy scan。
|Deps:新增/升级前说明必要性、版本、安全与 license；优先现有 Citadel/NIOSSH/NIO/Crypto/Sodium/标准库。

|Docs:每项事实一个 owner；行为/边界同步 requirements/architecture/security/verification；难逆决策写 `docs/engineering/01-decisions.md`；禁止重建旧 PLAN/TASKS/ADR/prototype 双真值。
|Risk:未授权且不可逆/扩范围/后果不清才确认；删文件、批量改动、权限/系统配置、schema、真实 runtime mutation、生产 API、全局包管理属高风险。
|Agents:仅用户明确要求委派/并行时使用；主线程保留范围、跨模块写入、提交和敏感决策。
|Review:先按严重度列 finding，给精确 `file:line`、风险、缺失测试；推断必须回查调用链。
|Deliver:说明原因/范围/影响/验证/风险，引用关键绝对路径与行号，不堆未请求后续任务。

<!-- TRELLIS:START -->
|Trellis:本仓库由 Trellis 管理；开始工作先运行 `python3 ./.trellis/scripts/get_context.py`，再按需要读取 `.trellis/workflow.md`、`.trellis/spec/`、`.trellis/tasks/` 与 `.trellis/workspace/`。`.trellis/tasks/`仅保留本地状态，不进入 Git 跟踪；禁止 `git add -f`，归档使用 `task.py archive <task> --no-commit`。
|Triage:无 active task 时先分类；小任务仅询问是否创建 Trellis task，用户未要求建 task 则直接最小闭环；复杂任务需先征得建 task 同意并进入 planning。
|Lifecycle:创建 task 不等于允许实现；Phase 1 先写/审 `prd.md`，复杂任务还需 `design.md` 与 `implement.md`，再 `task.py start` 后进入 Phase 2。
|CodexInline:本会话默认主线程直接实现/检查，不委派实现或检查子代理；写代码前读相关 `.trellis/spec/.../index.md` 与必要指南，改完后运行 `trellis-check` 或等价验证。
|Skills:规划/需求不清用 `trellis-brainstorm`；写代码前用 `trellis-before-dev`；质量验证用 `trellis-check`；重复 bug 用 `trellis-break-loop`；需要沉淀规则用 `trellis-update-spec`。
|Commands:若平台提供 `/trellis:*` 命令优先使用；否则用 `.trellis/scripts/get_context.py` 与 `.trellis/scripts/task.py` 的本地命令替代，并转述关键输出。
|Managed:保留 `TRELLIS:START/END` marker；此块由 Trellis 管理，未来 `trellis update` 可能覆盖块内内容；块外项目规则不得被 Trellis 更新改写。
<!-- TRELLIS:END -->
<!-- GRAPHIFY:START -->
|graphify:`graphify-out/{graph.json,GRAPH_REPORT.md}`|god nodes|community structure|cross-file relationships
|graphify rules:先读 `graphify-out/GRAPH_REPORT.md` 再看源码；跨模块问题优先 `graphify query`/`graphify path`/`graphify explain`；若存在 `graphify-out/wiki/index.md` 则优先导航该索引
|graphify update:改代码后运行 `graphify update .` 保持图谱同步；AST-only，无 API 成本
<!-- GRAPHIFY:END -->
