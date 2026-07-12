# AGENTS.md
|IMPORTANT:优先读取仓库文件、运行时指令与现有代码事实；检索结果、测试结果和日志优先于记忆，禁止想当然。
|适用范围:本文件覆盖整个仓库；更近目录的 `AGENTS.md` 可追加或覆盖；系统/开发者/用户当前指令优先。
|项目:Capsule|macOS 15+ 原生应用|Swift 6|SwiftPM package-first|`CapsuleCore` library + `Capsule` executable。
|产品事实:以 `docs/product/02-requirements.md`、`docs/engineering/00-architecture.md`、`docs/security/00-security-policy.md`、`docs/qa/00-verification.md` 为准；`Planned`/`Implemented`/`Verified` 不得混写。
|入口:`Package.swift`|应用 `Sources/CapsuleApp/CapsuleApp.swift`|核心 `Sources/CapsuleCore/`|测试 `Tests/{CapsuleCoreTests,CapsuleAppTests}`。
|目录:`Sources/CapsuleCore`=domain/persistence/security/SSH/typed runtime services|`Sources/CapsuleApp`=SwiftUI/AppModel/presentation|`Resources`=bundle metadata|`scripts`=build/test/package/launch。
|架构:SwiftUI View→`@MainActor AppModel`→Coordinator/Service/Adapter→SSH transport 或 local `ProcessRunner`；View 不直接持有 secret、拼接 shell command 或写持久化。
|执行边界:`RemoteCommandService` one-shot SSH exec|`SSHTerminalService` SSH PTY|`RemoteDockerAdapter` typed remote Docker/Compose|`AppleContainerAdapter` typed local `container`；四条路径禁止合并成万能 runner。
|状态真值:Host metadata/Vault 可持久化；Remote Docker 与 Local Runtime resource snapshot 默认 runtime-only，必须携带 target/`sampledAt`/capability/version/stale-error 语义；禁止 optimistic cache mutation。
|持久化:默认 `~/Library/Application Support/Capsule`，测试/启动隔离用 `CAPSULE_DATA_DIR`；metadata 与 Vault 使用 staged validation、copy-on-write/atomic replacement、失败保持磁盘与内存旧状态。
|Trellis 启动:`python3 ./.trellis/scripts/get_context.py`→`--mode phase`→`--mode packages`；先读 `.trellis/workflow.md`、相关 task artifacts 与 `.trellis/spec/<layer>/index.md` 指向的 Active 规范。
|Trellis 路由:新任务先取得创建许可；规划用 `trellis-brainstorm`；写代码前用 `trellis-before-dev`；写完用 `trellis-check`；完成会话用 `trellis-finish-work`。
|工作流:分析→计划→执行→验证；多步工作维护可验证计划且同一时间仅一个 `in_progress`；需求明确且风险可控时直接执行。
|假设:实现前声明会影响结果的歧义、边界和取舍；多种解释不可静默选择；可从代码/配置/测试查明的信息不得反问用户。
|范围:最小改动闭环；每个改动行回指需求；预计改动超过 5 个文件先拆分；禁止顺手重构、未请求的兼容层、依赖或文档。
|检索:优先 `rg`/`rg --files`；改值、常量、schema、事件或 helper 前先搜索所有定义与消费者；跨 3+ 层变更读 `.trellis/spec/guides/cross-layer-thinking-guide.md`。
|编辑:只用 `apply_patch` 做手工文件修改；保留用户未提交改动；只清理本次改动产生的 unused code/import，不删除既有死代码。
|Git:禁止 `git restore`、`git stash`、`git checkout`、`git worktree` 和历史改写；未明确要求不提交/推送；提交前复查 diff、测试与 secret，优先 Conventional Commits。
|构建:`scripts/build.sh`|clean=`scripts/build.sh --clean`|默认 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`，可由环境覆盖。
|单测:`scripts/test.sh`=`swift test`；局部验证优先 `swift test --filter <TestCase>`；修 bug 先写可失败的复现测试，新功能同步覆盖 happy/failure/boundary/cancel。
|集成:`scripts/test-integration.sh [--benchmark|--docker|--terminal]`；仅使用脚本创建的受控 Apple `container`/SSH/Docker fixtures，禁止对真实服务器或无恢复方案的本机 runtime 做 mutation。
|发布验证:`scripts/secret-scan.sh`→`scripts/package-app.sh`→`scripts/launch.sh --verify`→`plutil -lint build/Capsule.app/Contents/Info.plist`→`codesign --verify --deep --strict build/Capsule.app`。
|运行:`scripts/launch.sh`|调试/日志 `script/build_and_run.sh [run|--debug|--logs|--telemetry|--verify]`；验证启动必须使用隔离 `CAPSULE_DATA_DIR`。
|Swift:遵循 Swift 6 strict concurrency；共享可变状态优先 `actor`，UI state 限于 `@MainActor`，跨并发边界类型保持 `Sendable`；禁止用 `@unchecked Sendable` 掩盖未经证明的线程安全。
|代码:ASCII 标识符|小函数|低嵌套|显式输入输出/生命周期|无 silent fallback/mock success|错误必须 typed 且可观察；匹配现有命名和文件拆分风格。
|SSH:发送前重新校验 Host/Credential/Known Host；timeout/cancel 必须尽快返回精确错误并等待 owned transport/channel cleanup；public outcome 后 tracked activity 为零，late result 不得覆盖 winner。
|Remote Command:preview 与 actual request 必须来自同一 immutable request；stdout/stderr/status/duration 分离且 bounded；start Audit 失败阻止发送，terminal Audit 禁止 command/output/变量/secret。
|Terminal:PTY 与 exec 分离；xterm 资源保持 offline、checksum/license 可验证、禁止 navigation/network side effect；paste/control input、backpressure、resize、watchdog 和 cleanup 需覆盖测试。
|Docker:`RemoteDockerAdapter`/`RemoteDockerMutationAdapter` 是 version/capability/parser/command rendering owner；禁止 UI 拼命令、Docker TCP API、自动 sudo/chmod/group workaround；mutation 必须 plan→confirmation→drift check→execute→truth refresh。
|Local Process:只接受 absolute executable URL + argv + allowlisted environment + bounded output/timeout；禁止 `/bin/sh -c`、launcher executable、继承完整环境、stdin/PTY；非零退出可由 typed adapter 解析明确状态。
|Secrets:禁止 plaintext credential/master password/private key/passphrase/Vault payload 进入 metadata、Audit、日志、history、fixture evidence、源码或 diff；不得新增 Keychain/`ssh-agent` silent fallback。
|文件安全:应用数据目录/文件保持 `0700`/`0600`；恢复先校验 schema/envelope/KDF/UUID/kind 后原子替换；失败不得创建空库、旧路径 fallback 或部分提交。
|UI bridge:默认纯 SwiftUI；AppKit 仅限 `Sources/CapsuleApp/{CapsuleApp,TerminalView,TerminalSystemHandoff}.swift` 现有边界，WebKit terminal owner 为 `TerminalEmulatorAdapter.swift`；扩展前必须有明确需求并同步策略扫描。
|依赖:新增/升级依赖前说明必要性、版本策略、安全与 license 影响；优先复用现有 Citadel/NIOSSH/NIO/Crypto/Sodium 和标准库能力。
|文档:行为/边界/状态变化同步更新现有 `docs/PLAN.md`、`docs/TASKS.md` 或对应 architecture/security/QA evidence；新持久化格式、任意执行面、PTY/local process/runtime update contract 写 decision log，跨模块不可逆决策升级 ADR。
|文档语言:`.trellis/spec/` 按其 index 使用 English；其他文档匹配现有文件语言；禁止用文档把未验证能力宣称为 `Verified`。
|风险确认:删文件、批量改动、权限/系统配置、数据库或持久化 schema、真实 runtime update、生产 API/远端 mutation、全局包管理必须先获用户明确确认。
|代理:仅用户明确要求委派/并行代理时使用子代理；主线程保留范围裁剪、最终判断、跨模块写入与敏感决策。
|Review:用户要求 review 时先按严重度报告 findings，给出精确 `file:line`、风险与缺失测试；无证据的 reviewer 推断必须回查真实数据源和调用链。
|交付:用户可读输出默认简体中文；结论说明原因、范围、影响、已执行验证和未覆盖风险，引用关键文件行号；最终答复以 `Over!` 结尾。

<!-- TRELLIS:START -->
|Trellis:本仓库由 Trellis 管理；开始工作先运行 `python3 ./.trellis/scripts/get_context.py`，再按需要读取 `.trellis/workflow.md`、`.trellis/spec/`、`.trellis/tasks/` 与 `.trellis/workspace/`。
|Triage:无 active task 时先分类；小任务仅询问是否创建 Trellis task，用户未要求建 task 则直接最小闭环；复杂任务需先征得建 task 同意并进入 planning。
|Lifecycle:创建 task 不等于允许实现；Phase 1 先写/审 `prd.md`，复杂任务还需 `design.md` 与 `implement.md`，再 `task.py start` 后进入 Phase 2。
|CodexInline:本会话默认主线程直接实现/检查，不委派实现或检查子代理；写代码前读相关 `.trellis/spec/.../index.md` 与必要指南，改完后运行 `trellis-check` 或等价验证。
|Skills:规划/需求不清用 `trellis-brainstorm`；写代码前用 `trellis-before-dev`；质量验证用 `trellis-check`；重复 bug 用 `trellis-break-loop`；需要沉淀规则用 `trellis-update-spec`。
|Commands:若平台提供 `/trellis:*` 命令优先使用；否则用 `.trellis/scripts/get_context.py` 与 `.trellis/scripts/task.py` 的本地命令替代，并转述关键输出。
|Managed:保留 `TRELLIS:START/END` marker；此块由 Trellis 管理，未来 `trellis update` 可能覆盖块内内容；块外项目规则不得被 Trellis 更新改写。
<!-- TRELLIS:END -->
<!-- GRAPHIFY:START -->
|graphify:graphify-out/{graph.json,GRAPH_REPORT.md}|god nodes|community structure|cross-file relationships
|graphify rules:先读 `graphify-out/GRAPH_REPORT.md` 再看源码；跨模块问题优先 `graphify query`/`graphify path`/`graphify explain`；若存在 `graphify-out/wiki/index.md` 则优先导航该索引
|graphify update:改代码后运行 `graphify update .` 保持图谱同步；AST-only，无 API 成本
<!-- GRAPHIFY:END -->