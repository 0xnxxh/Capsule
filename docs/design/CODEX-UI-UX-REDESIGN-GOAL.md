# Codex Goal Prompt — Capsule UI/UX 全面改造

将下面整个代码块复制到新的 Codex session。该 Prompt 已明确授权创建 Trellis 任务、完成规划后进入实现、运行验证、提交每个独立阶段并归档任务；不需要为这些已明确动作重复确认。删除文件、持久化 schema、生产/真实远端 mutation、系统权限或全局环境变更等高风险操作仍须遵守仓库确认规则。

```text
/goal 基于仓库现有事实与 docs/design/00-design-system.md 的 Precision Workbench 目标，持续完成 Capsule 原生 SwiftUI UI/UX 全面改造，直到所有分阶段任务实现、验证、提交和归档完毕。不要只输出计划或停在设计讨论阶段。

工作目录：/Users/hoon/Projects/capsule

本 Prompt 明确授权：
1. 创建一个 Trellis parent task，并按可独立验证的范围创建 child tasks。
2. 为 parent/children 编写并收敛 prd.md、design.md、implement.md；规划完成后启动第一个 child 进入 Phase 2，无需再次询问是否开始实现。
3. 在不覆盖用户改动、不改写 Git 历史的前提下修改 Sources、Tests、Resources、现有 docs 与必要脚本。
4. 为每个独立 child 完成实现、trellis-check 或等价质量检查、文档同步、Conventional Commit 和 task archive；持续推进下一 child，直到 parent 集成验收完成。
5. 可对只读审计、测试面扫描和独立视觉/文档复核使用 subagent；任何 subagent 结论必须由另一个独立 subagent 二次验证后才能进入最终判断。主线程保留范围裁剪、跨模块改动、最终设计决策和提交。

先执行：
- 读取仓库 AGENTS.md 和所有适用的更近作用域指令。
- 使用 trellis-start 获取当前任务、工作树、workflow 和 packages 上下文。
- 读取 graphify-out/GRAPH_REPORT.md，并用 graphify query/path/explain 辅助跨模块导航；所有结论回查当前源码。
- 读取 docs/README.md、docs/CONTEXT.md、docs/product/02-requirements.md、docs/engineering/00-architecture.md、docs/security/00-security-policy.md、docs/qa/00-verification.md。
- 完整读取 docs/design/00-design-system.md、docs/design/prototype/README.md、docs/design/prototype/design-qa.md，并运行 docs/design/prototype/ 作为视觉/交互参考。
- 用 Computer Use 启动当前原生应用，记录改造前主要页面、窗口尺寸、主题、键盘、错误、empty/stale/Last-Known/unsupported 和 destructive flows；不得连接或修改真实服务器/生产 runtime。

产品目标：
1. 建立一套贯穿全产品的 Capsule 自定义 visible UI system。可以使用 SwiftUI semantic primitives，但不得暴露系统默认 Button/Form/Picker/Toggle/Table/ContentUnavailableView/sheet/alert/confirmationDialog 外观。
2. 统一各页面的信息架构、交互语法、组件尺寸、间距、状态表达、错误呈现和操作反馈。
3. 在 760、960、1180、1440 宽度以及 480、600、760 高度下合理布局；禁止窗口级横向溢出、重叠、不可达 persistent action 或无退出模型的 overlay。
4. 统一简洁文案、术语、排版和本地化布局。所有静态用户文案进入 String Catalog，不在 View 内拼接。
5. 实现 AppearanceMode.system/light/dark，覆盖应用与 Terminal；实现 Follow System/English/简体中文应用内语言切换并即时生效。
6. 保留当前全部已验证业务行为、安全边界、runtime truth、immutable request、drift check、post-action refresh、Audit/redaction、timeout/cancel/cleanup 与四类执行面分离。UI 改造不得借机重写 CapsuleCore 或降低错误精度。

建议 Trellis task map（可基于真实依赖调整，但必须保持独立验收）：
1. Parent：Gate 8 Precision Workbench UI/UX Redesign，拥有总需求、child 顺序、跨 child 验收与最终集成。
2. Child 1 — Design Foundation：semantic Dark/Light tokens、AppearanceMode、typography/spacing/radius、custom Button/IconButton/Field/Select/Segmented/Toggle/Status/Panel/Modal/Empty/Failure/Table primitives、String Catalog 与 locale preference、Terminal theme contract。
3. Child 2 — Responsive Shell：Application Sidebar、Host Rail、Host Header/Tabs、Local Runtime subnav、inspector/drawer、窗口断点、focus/keyboard/VoiceOver 基础。
4. Child 3 — Hosts & Security：Host Overview、Host Editor、Vault、Known Host、Passphrase、backup/restore 与对应 loading/empty/error/offline/stale states。
5. Child 4 — Commands & Terminal：Command Snippets composer、immutable review、structured result、Terminal chrome、paste safety、handoff 与终态反馈。
6. Child 5 — Remote Docker/Compose：Containers/Images/Compose tables、inspector、logs/stats/detail、capability/error/Last-Known、mutation/destructive review。
7. Child 6 — Local Runtime：Dashboard、Containers、Images、Volumes、Networks、Registries、System、History、Diagnostics 的同构资源工作区与 mutation flows。
8. Child 7 — Tools & Settings：Command Snippets library/editor、Global/Host Audit、General/Security/Local Data/Terminal settings、theme/language controls。
9. Child 8 — Integration & Release QA：完整 theme/locale/size/state matrix、accessibility、Computer Use screenshot comparison、XCUITest/packaged UI coverage、build/test/integration/secret/package/codesign/isolated launch 与文档状态收敛。

实现规则：
- 写代码前对每个 child 使用 trellis-before-dev，读取 child artifacts、frontend spec index、相关规范与 cross-layer guide。
- 优先删除重复的系统默认视觉用法，再建立最少且明确的 design-system components；禁止为了指标制造转发层或万能组件。
- SwiftUI View 不直接持有 secret、不拼 shell command、不写持久化、不乐观修改 runtime truth。
- AppKit/WebKit 边界不得扩大，除非需求无法由现有允许边界实现并完成策略/测试同步。
- 新增/升级依赖必须先说明必要性、版本、安全和 license；默认不得新增依赖。图标使用 SF Symbols。
- 保护所有公开接口、持久化数据和现有调用方；本次目标不包含 schema migration，除非真实实现证据证明不可避免并先获得确认。
- 每个行为变更先补测试；纯视觉/布局可用组件测试、source policy test、snapshot/Computer Use 和最小可重复验证。
- 不允许 silent fallback、mock success、错误降级、空数据冒充成功、隐藏 stderr、把 stale/unknown 显示为 healthy。
- 所有 icon-only control 有 accessibilityLabel、help/tooltip 和稳定 identifier；overlay 有 scrim、close、Escape、focus trap/return 和背景隔离。
- 关键内容字号/对比度满足 docs/design/00-design-system.md；支持 reduced motion 与 200% text scaling。

每个 child 的完成门：
- 需求和 acceptance criteria 全部映射到实际代码/测试/文档。
- 受影响的局部测试、swift test、scripts/build.sh 通过。
- 按风险运行相关 integration；不得对真实服务器或无恢复方案的本机 runtime mutation。
- scripts/secret-scan.sh 通过。
- 原生应用使用隔离 CAPSULE_DATA_DIR 启动并通过 Computer Use 关键路径验证。
- 将目标截图与实现截图放入同一 side-by-side comparison 后审查；P0/P1/P2 必须修复并重拍同尺寸同状态证据。
- 更新 docs/PLAN.md、docs/TASKS.md、对应 architecture/security/QA evidence；未验证能力不得标记 Verified。
- 复查 git diff、无 secret、无用户改动覆盖后提交 Conventional Commit 并归档 child task。

Parent 最终完成门：
- 五项用户目标全部在原生 SwiftUI 中实现：统一自定义 visible components、统一交互、响应式无重叠/溢出、统一文案、Dark/Light/System 与 i18n。
- Host、Remote Command、Terminal、Remote Docker/Compose、Local Runtime、Vault、Audit、Settings 的已验证业务能力无回归。
- Dark/Light × English/简体中文 × 760/960/1180/1440 主矩阵和短窗口通过；System 跟随 macOS 实时更新。
- loading、empty、filter-empty、fresh、stale、Last-Known、partial、unsupported、permissionDenied、failure、executedUnconfirmed、outcomeUnknown 与 destructive drift flows 均有可见且一致的 UI。
- VoiceOver 名称、键盘路径、focus、reduced motion、200% text scaling 和稳定 UI identifiers 通过。
- clean build、全量 unit、相关 controlled integration、benchmark、secret scan、package、plist、codesign、isolated launch、packaged UI smoke 全部通过。
- 最终 design QA 没有未解决 P0/P1/P2；docs/design/00-design-system.md 与原生实现一致，状态从 Planned 更新为 Verified 仅在所有证据完成后进行。
- Parent/children 全部有可审查提交并归档；不 push，除非我另行明确要求。

持续工作要求：
- 这是完整改造 Goal，不要在完成首个组件、首个页面、计划或审计后停止。
- 同一时间只推进一个可验证 child，完成并提交后继续下一个。
- 每 60 秒以内给出简短、具体的进展更新。
- 如果出现需要新权限、不可逆变更、真实 runtime mutation、依赖新增或产品范围决策的阻塞，明确说明证据与可选方案；其他可从仓库查明的问题自行调查并继续。
- 最终交付必须给出 commit 列表、task archive、关键文件、验证矩阵、未覆盖风险和可复现命令。
```
