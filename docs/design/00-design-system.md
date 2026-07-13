# Capsule UI/UX Framework — Precision Workbench

状态：Native implementation `Verified` / HTML prototype `Verified`

版本：1.0

日期：2026-07-13

> 本文是 Gate 8 原生 SwiftUI 实现与后续维护的设计 source of truth。实现状态仍以仓库代码、测试和 `docs/qa/gate8-integration-release-evidence.md` 为准。

## 1. 结论

Capsule 应采用“Precision Workbench”方向：一个紧凑、可信、面向基础设施操作的 macOS 工作台。视觉上延续深色冷灰基底、低圆角、细分隔线与克制的薄荷绿强调；交互上统一为“选择上下文 → 查看当前真值 → 预览不可变请求 → 明确确认 → 执行 → 刷新真值”。

参考方向来自 `awesome-design-md` 中 Linear 的精密工具感、HashiCorp 的基础设施可信度，以及 Warp 对命令表面的处理方式。最终方案不是这些产品的拼贴，而是围绕 Capsule 的 Host、SSH、Docker、Apple container、Vault 与 Audit 领域重新组织。

必须避免：营销型大标题、装饰渐变、发光边框、过度圆角、卡片套卡片、没有产品语义的图标、聊天气泡式命令输出、每个页面各自发明控件，以及通过颜色掩盖 stale、unknown 或 failure。

## 2. 设计依据与审计结论

### 2.1 Gate 8 启动时的仓库事实

- 原生应用为 macOS 15+、Swift 6、SwiftPM、SwiftUI。
- 主界面采用固定三栏 shell，核心数据边界与操作模型已经形成。
- UI 大量使用系统默认 `Form`、`Table`、`ContentUnavailableView`、`borderedProminent`、sheet 与 confirmation dialog 外观。
- 9 个固定暗色 token 不能构成真实 Light 主题；设置中的布尔值只表达“强制 Dark / 跟随系统”，不表达显式 Light。
- 产品源码没有可工作的 String Catalog、翻译资源或应用内语言选择链路。
- 窗口最小宽度 900px，而三栏最小宽度之和也为 900px，未给分隔条与内容留余量。
- Local Runtime 是一张高密度长滚动页；目标方案将其拆为稳定的上下文导航与同构资源页面。
- 旧设计文档鼓励系统默认控件外观，与本次目标冲突，应由本文取代其视觉与组件规则；安全和执行边界仍以工程与安全文档为准。

### 2.2 运行时验证发现

- 当前 Settings、Vault、Host Editor、Command Preview、Terminal failure 与 Docker error 的控件和反馈层级不一致。
- 当前 Follow System 容易被理解为 Light；必须改为 System / Light / Dark 三态。
- Command Preview 的输出策略、风险与 immutable request 关系需要更明确。
- Docker 刷新失败、Terminal failure、命令失败不能分别退回系统 alert、页面文本或无结构提示；必须使用统一 failure surface。
- 900px 附近三栏信息拥挤；Local Runtime 在窄窗下信息量过大。

## 3. 产品设计原则

1. **Truth before action**：所有资源页面先说明当前真值、采样时间、能力版本和 stale/error 状态，再允许操作。
2. **Target always visible**：远端命令、终端、Docker 与 destructive action 必须持续显示 Host、环境和对象 identity。
3. **One interaction grammar**：所有创建、编辑、执行与破坏性操作共享同一表单、复核、结果结构。
4. **Dense, not cramped**：密度来自清楚的行列、轻量分隔和稳定层级，不来自 8px 正文或挤压操作区。
5. **No silent fallback**：unsupported、permission denied、unknown outcome、Last-Known 与 empty 必须互相区分。
6. **Native behavior, custom appearance**：保留 SwiftUI 的语义、键盘、焦点、VoiceOver 和窗口行为，但所有可见组件必须使用 Capsule 自定义样式。
7. **Localization is layout**：文案长度、复数、日期、数字和 RTL 扩展空间从组件设计阶段考虑，而不是最后替换字符串。
8. **Calm confidence**：绿色只代表 healthy、verified 或主行动；红色只代表 error、offline 或 destructive；不把状态色当装饰色。

## 4. 信息架构

### 4.1 顶层导航

```text
Capsule
├── Hosts
├── Local Runtime
├── Command Snippets
├── Audit Log
└── Settings

Global session control
└── Encrypted Credential Vault
```

`Needs attention` 是 Hosts 上下文内的过滤器，不再占一个顶层导航入口。Vault 是全局会话状态与安全入口，不与普通 Settings 混为一页。

### 4.2 Hosts 工作区

```text
Application Sidebar | Host Rail | Host Workspace
                                  ├── Overview
                                  ├── Docker
                                  │   ├── Containers
                                  │   ├── Images
                                  │   └── Compose
                                  ├── Commands
                                  ├── Terminal
                                  └── Audit
```

- Host Rail 只在 Hosts 上下文出现。
- 选中的 Host identity、address、environment、group 与 health 始终出现在 Host Header。
- Docker、Commands、Terminal 与 Audit 不创建另一套顶层 shell。
- 选择新 Host 后默认回到 Overview；正在执行的前台操作需要明确取消或完成清理。

### 4.3 Local Runtime 工作区

```text
Application Sidebar | Local Runtime Navigation | Resource Workspace
                                                ├── Dashboard
                                                ├── Containers
                                                ├── Images
                                                ├── Volumes
                                                ├── Networks
                                                ├── Registries
                                                ├── System service
                                                ├── History
                                                └── Diagnostics
```

Local Runtime 不再是一张无限增长的长页面。每个资源域使用同构的 toolbar、list/table、inspector、empty/error 状态和 mutation review。

## 5. 窗口与响应式布局

### 5.1 支持范围

- 推荐默认窗口：`1220 × 760`。
- 设计最小窗口：`760 × 540`。
- 终端可维持其独立最小内容约束，但不应迫使整个主窗口始终三栏并排。
- 支持短窗口到 480px 高：内容区滚动，header、tabs 和 modal actions 不重叠。

### 5.2 布局断点

| 范围 | Shell | Host Rail / Subnav | Inspector | 内容策略 |
| --- | --- | --- | --- | --- |
| `>= 1440` | 216px Sidebar | 304px rail | 常驻 320–360px | 完整列、完整文案 |
| `1180–1439` | 216px Sidebar | 276px rail | 常驻 278–320px | 次要列可隐藏 |
| `961–1179` | 68px 图标 Sidebar | 260px rail | 右侧 overlay | table 横向滚动或隐藏低优先列 |
| `760–960` | 58–68px 图标 Sidebar | overlay drawer | 全宽 overlay | 主内容单栏；tabs 保留可访问名称 |

### 5.3 响应式规则

- 不按比例缩小字体；改变布局而不是压缩信息。
- 低优先级文本隐藏后，按钮必须保留 `accessibilityLabel` 与 tooltip。
- overlay drawer 必须有 scrim、关闭按钮、Escape 关闭和明确的层级阴影。
- table 先按列优先级隐藏；仍需完整数据时允许局部横向滚动，禁止让整个窗口横向溢出。
- Header actions 在窄窗下先隐藏文字，仅保留有 label 的图标；primary 与 destructive 不能隐藏到无入口。
- Modal 使用 `max-height` 与内部滚动，footer 始终可见。

## 6. 视觉系统

### 6.1 品牌气质

- 精密：对齐、轻分隔、稳定网格。
- 可信：状态语义明确，危险操作可解释。
- 克制：无装饰性渐变、无无意义插画、无大面积阴影。
- 工具感：数据、命令、时间和 identity 是视觉主体。

### 6.2 颜色 token

Dark：

| Token | Value | 用途 |
| --- | --- | --- |
| `bg.app` | `#0B0F13` | 窗口背景 |
| `bg.sidebar` | `#0D1116` | 主导航 |
| `bg.rail` | `#10151B` | 二级导航 |
| `bg.main` | `#0E1319` | 内容画布 |
| `bg.panel` | `#121922` | panel / inspector |
| `bg.raised` | `#161E28` | control / selected surface |
| `bg.hover` | `#19222D` | hover |
| `border.subtle` | `#202933` | 分区线 |
| `border.default` | `#2A3541` | 控件边框 |
| `text.primary` | `#EEF3F1` | 主文本 |
| `text.secondary` | `#9BA8AA` | 次级文本 |
| `text.tertiary` | `#829095` | metadata；小字号保持约 AA 对比度 |
| `accent` | `#69C4A3` | primary / healthy / verified |
| `warning` | `#E3AD64` | degraded / requires attention |
| `danger` | `#E97676` | error / destructive |
| `info` | `#79A9D8` | info / link |

Light：

| Token | Value |
| --- | --- |
| `bg.app` | `#E7EBE9` |
| `bg.sidebar` | `#ECEFED` |
| `bg.rail` | `#F3F5F3` |
| `bg.main` | `#F7F8F6` |
| `bg.panel` | `#FFFFFF` |
| `bg.raised` | `#FAFBF9` |
| `bg.hover` | `#E9EEEB` |
| `border.subtle` | `#DFE4E1` |
| `border.default` | `#D2DAD6` |
| `text.primary` | `#17221E` |
| `text.secondary` | `#52615B` |
| `text.tertiary` | `#66736E` |
| `accent` | `#267A60` |
| `warning` | `#9E631A` |
| `danger` | `#B43D46` |
| `info` | `#356F9F` |

规则：

- SwiftUI 代码不直接写颜色值；只使用 semantic token。
- 所有 token 在 Light、Dark、High Contrast 下都有映射。
- Terminal theme 与应用 theme 同源，但保留 ANSI 颜色语义。
- disabled 不能只降低 opacity 到不可读；同时改变 foreground、border 与交互状态。

### 6.3 字体

- UI：系统 `SF Pro Text` / SwiftUI system font，避免联网字体与离线指标漂移。
- 命令、地址、ID、时间与数值：`SF Mono`。
- Page title：20pt / semibold。
- Section title：15–16pt / semibold。
- Body / table：12–13pt。
- Label：11–12pt / medium。
- Caption / metadata：最低 10–11pt；8–9pt 仅允许非关键装饰性刻度，产品文案禁止。
- 中文不使用强制 uppercase 或过大的 tracking；英文 eyebrow 可使用 0.08–0.1em tracking。

### 6.4 间距与形状

- 基础 spacing：`4, 8, 12, 16, 20, 24, 32`。
- control 高度：compact 36px；导航行 40px；表格行 40–44px；触摸板/辅助操作目标不得低于 36px。
- radius：4 / 6 / 8 / 10px；不使用 16px 以上通用圆角。
- panel 间距 12–16px；page padding 20px，窄窗 12px。
- elevation 只用于 modal、menu、drawer 与 overlay inspector；静态 panel 以 border 和背景层级区分。

### 6.5 图标

- SwiftUI 使用 SF Symbols；HTML 参考使用 Phosphor Icons。
- 同一 surface 内统一 16–18px，主 identity 可使用 20–24px。
- 图标必须与文字或 accessibility label 一起出现。
- 禁止 emoji、文本符号、手工 SVG 或 CSS 图形替代产品图标。

## 7. 组件框架

所有组件应放入统一 presentation layer，例如 `Sources/CapsuleApp/DesignSystem/`。底层可以使用 SwiftUI primitive，但不能暴露系统默认视觉。

| 目标组件 | 替代当前做法 | 关键合同 |
| --- | --- | --- |
| `CapsuleButtonStyle` | `.borderedProminent` / 默认 Button | secondary / primary / danger；统一高度、focus、disabled |
| `CapsuleIconButton` | 裸图标 Button/Menu | 36px；label、help、tooltip；selected/danger |
| `CapsuleTextFieldStyle` | 默认 TextField/SecureField | label、hint、error、mono、focus ring |
| `CapsuleSelect` | 默认 Picker 外观 | 自定义 field surface；键盘与 VoiceOver 语义不丢失 |
| `CapsuleSegmentedControl` | system segmented Picker | 统一选中背景、边框、label |
| `CapsuleToggleStyle` | 默认 Toggle | row label + detail + switch；完整点击区域 |
| `StatusPill` | 任意彩色 Text | semantic state + dot + text，不只靠颜色 |
| `SurfacePanel` | 临时 roundedRectangle | 8px radius、subtle border、统一 padding |
| `SectionHeader` | 页面各自 HStack | title、detail、optional action |
| `CapsuleDataTable` | 默认 Table | 列优先级、sticky header、selection、keyboard、horizontal scope |
| `ResourceInspector` | sheet/任意详情 | identity、facts、usage、logs、actions 固定顺序 |
| `CapsuleEmptyState` | ContentUnavailableView | 原因、当前真值、下一步；不可把 failure 当 empty |
| `FailurePanel` | Alert/裸错误文字 | category、summary、evidence、retry/copy/handoff |
| `CapsuleModal` | 固定尺寸 sheet 内容 | header/body/footer；自适应高度；initial focus、Escape |
| `ReviewToggle` | 普通 checkbox | 绑定 immutable request；request 变化后自动失效 |
| `ToastCenter` | 临时 overlay | `role=status` 等价语义；2.6–5s；重要错误不使用 toast |

### 7.1 状态组件

必须有以下互斥状态：

- `loading`：保持页面骨架，只替换正在加载的 region。
- `empty`：查询成功但集合为空，或筛选结果为空；说明是哪一种。
- `fresh`：展示 sampledAt 与 capability/version。
- `stale / Last-Known`：保留旧数据，明确旧数据时间与最近错误。
- `partial`：部分资源成功，列出失败域。
- `unsupported`：说明版本/能力要求，不提供假操作。
- `permissionDenied`：说明权限边界，不自动 sudo/chmod/group workaround。
- `failure`：结构化展示 typed error 与安全证据。
- `outcomeUnknown`：可能已 dispatch，但 truth 未确认；绝不显示 success。

## 8. 统一交互语法

### 8.1 Refresh

- 页面级 Refresh 只刷新当前 scope。
- 点击后按钮进入 progress 状态，保留原数据。
- 成功时更新 sampledAt；失败时保留 Last-Known 并显示错误。
- 短暂成功可用 toast；失败必须进入页面状态或 FailurePanel。

### 8.2 创建与编辑

```text
Open form → validate fields → review target/impact → save/dispatch → refresh truth → result
```

- Add Host 使用两步：Host metadata → Credential binding。
- 表单错误显示在字段下，不使用只有标题的系统 alert。
- Save 后只有磁盘与内存状态都成功才关闭；失败保留输入。

### 8.3 Remote Command

```text
Manual / Snippet → typed inputs → immutable preview → explicit review → dispatch → bounded result
```

- Preview 固定显示 Host、environment、rendered command、risk、timeout、stdout/stderr/combined limits。
- Preview 与发送必须来自同一 request ID。
- request 任何变化都清除 review confirmation。
- 结果分别显示 stdout、stderr、exit status、duration、timeout/cancel。

### 8.4 Mutation 与 destructive action

```text
Intent → fresh impact plan → confirmation bound to plan → drift check → execute → truth refresh
```

- 普通 mutation 使用 Review modal。
- destructive modal 额外显示对象 ID、依赖、affected count、不可逆性、恢复方式。
- danger button 只在 review toggle 成立后可用。
- cancellation 不宣称 rollback。

### 8.5 Terminal

- Terminal 是独立 PTY surface，不与 command result 混用。
- Toolbar 固定显示 connected/disconnected、Host、terminal type、尺寸、handoff 与 disconnect/reconnect。
- paste safety 处理多行与控制字符。
- transcript/input/output 默认不持久化。
- Close、切换 Host、Vault lock 与 shutdown 必须等待 cleanup。

### 8.6 Overlay 与焦点

- Drawer：scrim + close button + Escape + focus return。
- Modal：打开时将焦点置于 close 或第一个 field；关闭后返回触发控件。
- 对核心危险流程实现 focus trap；普通 inspector 不 trap。
- 所有 icon-only control 必须有 accessibility label 与 tooltip。

## 9. 页面规格

### 9.1 Application Sidebar

- 顶部：Capsule identity、折叠控制。
- 中部：Hosts、Local Runtime、Command Snippets、Audit Log、Settings。
- 底部：Vault 状态与语言提示。
- 选中态：raised background + 2px accent leading bar。
- 折叠后只保留图标，但辅助技术名称完整。

### 9.2 Host Rail

- Header：All Hosts、Add Host。
- Search：支持 `⌘K` 聚焦。
- Filter：All Hosts / Needs attention。
- Row：status、name、address、environment/group、latency。
- 选中态不改变行高；长文本单行截断并提供完整 tooltip。

### 9.3 Host Overview

- Header：Host identity、health、address、environment、group、Refresh、Open Terminal、More。
- Status strip：当前状态、最近采样、下次后台刷新；stale 时替换为 warning。
- Metrics：latency、CPU、memory、root disk、uptime。
- Connection：Host、User、Port、Credential reference、Known Host、Default path。
- Recent activity：脱敏、短摘要、时间；View all 进入 Host Audit。

### 9.4 Remote Docker / Compose

- Segmented resource switch：Containers / Images / Compose。
- Toolbar：sample version/time、Filter、primary action。
- Table：列稳定，不因 stats 更新改变行高。
- Inspector：identity/status → facts → live usage → recent logs → actions。
- 宽窗常驻 inspector；窄窗 overlay inspector，可关闭。
- daemon unavailable、permission denied、unsupported parser、stale snapshot 使用不同 failure state。

### 9.5 Commands

- Manual / Snippet 共享一个 composer。
- 依次显示 command、timeout、output limits、secret policy、Review Command。
- Last Result 使用结构化 result panel；输出使用 mono surface，不使用对话气泡。

### 9.6 Terminal

- 使用整个 Host workspace 内容区。
- terminal chrome 永远显示连接真值。
- Open in Terminal.app 先说明安全 handoff 边界。
- 断开后显示 Reconnect，不能把旧 terminal 当仍连接。

### 9.7 Host Audit / Global Audit

- Host Audit 自动锁定当前 Host scope。
- Global Audit 支持 search、outcome、event、date filters。
- Audit 文案本地化；event identifier 可保持稳定英文 enum，但用户摘要需翻译。
- Export 只导出当前 filter scope，并明确不含 raw commands/output/secrets。

### 9.8 Local Runtime Dashboard

- Health summary：CLI、service、architecture、capability schema。
- Metrics：Containers、Images、Volumes、Networks。
- Recent Activity：typed local actions，不混入远端 Host 活动。
- 计数与资源页必须来自同一 snapshot；筛选为空时写“无匹配项”，不得写“没有资源”。

### 9.9 Local Runtime Resource Pages

- Containers / Images / Volumes / Networks / Registries 使用同构 list/table + inspector。
- Built-in、in-use、unsupported、credential-owned-by-Keychain 等状态明确标注。
- mutation 一律进入 plan/review；不在 row 内直接执行 destructive action。

### 9.10 System service

- 显示 service、state、binary、CLI version、kernel readiness。
- Start/Stop/Update 使用独立 impact review。
- Installer handoff 与 post-update verification 作为可见步骤。

### 9.11 Diagnostics

- 先显示 allowlist preview 与 Always excluded。
- Export 前选择目标位置。
- 不含 host/IP、path/raw command、secret、stdout/stderr/inspect payload。

### 9.12 Command Snippets

- 列表显示 Name、Template、Risk、Allowed environments。
- Editor 显示 typed variables、required、secret、default、environment 与 risk。
- 删除与高风险变更需要 confirmation。

### 9.13 Settings

四个 section 使用同一页内导航：

1. General：System / Light / Dark、Language、Background refresh。
2. Security：Vault、Known Host policy、lock on sleep、session cleanup。
3. Local data：data path、schema、permissions、backup/restore、Audit retention。
4. Terminal：font size、scrollback、theme mapping、paste safety。

Settings section 必须真正切换内容，不能只是视觉按钮。

### 9.14 Security surfaces

- Vault：Unlocked/Locked、credential count、backup、master password、Lock now。
- Known Host：fingerprint、algorithm、Host identity、accept/reject；changed key 使用 danger state。
- Passphrase：只为当前 immutable request 解锁；不默认持久化。
- Backup/Restore：metadata 与 encrypted Vault 分开表达，验证失败不改变当前状态。

## 10. Light / Dark / System 实现合同

建议模型：

```swift
enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}
```

- `system` 跟随 macOS；`light` 与 `dark` 明确覆盖。
- Theme token 通过 environment 注入；View 不读取 `preferDarkAppearance` 布尔值。
- Terminal bridge 接收明确 theme payload；切换后不重建 session。
- Theme 选择立即预览，Save 只用于持久化其他设置时也必须保持一致反馈。
- 所有主题验证正文、secondary、disabled、status、focus、selection 与 code surface 对比度。

## 11. i18n 实现合同

### 11.1 支持模式

- Language：Follow System / English / 简体中文。
- 使用 String Catalog（`.xcstrings`）作为唯一 UI 文案源。
- 使用 `LocalizedStringResource` 或集中 `Copy` 类型；禁止 View 内字符串拼接。
- 日期、时间、数字、字节、百分比、duration 与 plural 使用 FormatStyle。
- CLI raw output、path、Host name、image reference、event enum 不翻译；用户可见 label 与摘要翻译。

### 11.2 布局要求

- 组件为英文长度预留 30%，德语等未来语言预留 40%。
- 中文不强制 uppercase；状态 pill 可使用正常字重。
- 不依赖固定字符宽度计算按钮。
- 截断必须可通过 tooltip/VoiceOver 读取完整内容。
- Locale 切换立即生效，不要求重启应用。

### 11.3 文案规则

- 标题使用名词或明确动作，不使用口号。
- 按钮使用动词 + 对象：`Run container`、`Review command`、`Export diagnostics`。
- Error 结构：发生了什么 → 当前状态 → 用户能做什么。
- 避免 `Something went wrong`、`OK`、`Done` 等无上下文文案。
- 同一动作全产品使用同一术语：Host、Vault、Command Snippet、Local Runtime、Refresh、Review。

## 12. Accessibility 与键盘

- 所有 icon-only control：accessibility label、help/tooltip、稳定 identifier。
- Focus ring 使用 `focus` token，不能被自定义背景吞掉。
- 关键文本与背景满足 WCAG AA；状态不能只靠颜色。
- 支持 Reduced Motion；pulse 等动画在该模式下停止。
- 支持 200% text scaling：允许 header/actions 换行或转为 overflow，不裁切主行动。
- 表格支持键盘 selection、上下移动、Return 打开 inspector。
- `⌘K` 搜索 Host，`⌘R` 刷新当前 scope，`⌘.` 取消当前可取消操作，Escape 关闭最上层 overlay。
- Toast 使用 live region 等价语义；错误不能只用会自动消失的 toast。

## 13. SwiftUI 迁移建议

### Phase 1：Foundation

- 新建 semantic theme、appearance mode、spacing、radius、typography。
- 新建 Button、IconButton、Field、Select、Segmented、Toggle、StatusPill、Panel、Modal、Empty/Failure components。
- 建立 String Catalog 与 language preference。
- 为现有 terminal bridge 增加 Light/Dark theme payload。

验收：组件 gallery 在 Light/Dark、English/Chinese 下无系统默认视觉泄漏。

### Phase 2：Shell 与响应式

- 改造 Workspace shell 与顶层导航。
- Hosts 以三栏/overlay drawer 响应式呈现。
- Local Runtime 拆分为 subnav + resource workspace。
- 统一 toolbar、header、tabs、inspector。

验收：760、960、1180、1440 宽度及 480/650/760 高度无窗口级 overflow、重叠或不可达 controls。

### Phase 3：核心工作流

- Host Overview / Editor / Vault / Known Host。
- Commands / Command Preview / Result。
- Terminal chrome 与 handoff。
- Remote Docker / Compose table、inspector、mutation review。

验收：所有操作遵循 immutable review 与 truth refresh；系统 alert 不作为核心错误 UI。

### Phase 4：Local Runtime 与工具页

- Dashboard、resource pages、System、History、Diagnostics。
- Snippets、Global Audit、Settings 四 section。
- empty/loading/stale/partial/unsupported/permission/failure/outcomeUnknown 状态。

### Phase 5：可访问性与发布验证

- VoiceOver、keyboard、focus、reduced motion、text scaling。
- 主题/语言/窗口矩阵 computer-use 回归。
- 建立稳定 accessibility identifiers 与 XCUITest 覆盖。

## 14. 验证矩阵

### 14.1 尺寸

| Width | Height | 必测内容 |
| --- | --- | --- |
| 1440 | 900 | 完整三栏、完整 Docker inspector |
| 1180 | 760 | rail 压缩、metric wrap、完整操作 |
| 960 | 760 | icon sidebar、overlay inspector |
| 760 | 600 | Host drawer、Local Runtime drawer、tabs icon mode |
| 760 | 480 | 短窗口、modal footer、滚动可达性 |

### 14.2 主题与语言

- Dark + English。
- Dark + 简体中文。
- Light + English。
- Light + 简体中文。
- System 在 macOS Light/Dark 切换时即时更新。

### 14.3 功能状态

- loading、empty、filter-empty、fresh、stale、Last-Known、partial。
- offline、permission denied、unsupported、parser failure、timeout、cancelled。
- destructive confirmed、drift blocked、executed but unconfirmed、outcome unknown。
- Vault locked/unlocked/wrong password/damaged/missing。
- Terminal connected/disconnected/reconnecting/failure。

### 14.4 每轮验证方法

1. 用隔离 `CAPSULE_DATA_DIR` 启动原生应用。
2. 固定测试数据与窗口尺寸。
3. 逐项操作顶层导航、tabs、drawer、modal、form、filter、theme、locale。
4. 截取实现与目标同状态截图，合并成 side-by-side 证据后比较。
5. 检查控制台/系统日志、可访问名称、键盘焦点与窗口 overflow。
6. 将问题按 P0/P1/P2/P3 记录；P0–P2 修复后重拍同尺寸同状态证据。

## 15. 验收标准

### 对应需求 1：统一组件

- 核心 UI 不出现系统默认 Button、Form、Picker、Toggle、Table、empty state 的裸视觉。
- 所有页面只使用 design system token 和组件。
- destructive、status、field error、focus、disabled 外观全局一致。

### 对应需求 2：统一交互

- 同类操作拥有相同的打开、校验、复核、执行、结果流程。
- 控件高度、行高、padding、section gap 在规定 token 内。
- Target、risk、impact、truth refresh 规则在 Remote 与 Local Runtime 一致。

### 对应需求 3：响应式

- 760–1440px 目标宽度无窗口级横向 overflow、重叠、裁切的 persistent action。
- overlay 有退出模型；table 的局部 overflow 不影响整个窗口。
- 短窗口下 modal footer 与主操作可达。

### 对应需求 4：文案

- 用户可见静态文案全部来自 String Catalog。
- 同一概念只使用一个术语。
- 每个 empty/error 状态说明原因与下一步。

### 对应需求 5：主题与多语言

- System / Light / Dark 三态真实存在并覆盖 Terminal。
- Follow System / English / 简体中文即时切换。
- 四个主题/语言组合与所有关键状态通过截图和交互验证。

## 16. 原型与证据

- [原型说明](prototype/README.md)：设计依赖边界、运行和构建方式。
- [交互原型入口](prototype/index.html)：通过 Vite local preview 运行。
- [选定视觉方向](prototype/evidence/reference-direction-1.png)。
- [最终桌面证据](prototype/evidence/overview-dark-en-1440.png)。
- [Light / 中文本地资源证据](prototype/evidence/local-containers-light-zh-1440.png)。
- [窄窗口 Host drawer](prototype/evidence/host-drawer-dark-en-760.png)。
- [窄窗口 Local Runtime drawer](prototype/evidence/runtime-drawer-dark-en-760.png)。
- [Command Review](prototype/evidence/command-review.png)。
- [Destructive Review](prototype/evidence/destructive-review.png)。
- [最终 side-by-side](prototype/evidence/source-vs-overview.png)。
- [原型 QA 结论](prototype/design-qa.md)。

运行原型：

```bash
cd docs/design/prototype
npm install
npm run dev -- --host 127.0.0.1 --port 4173
```

构建验证：

```bash
cd docs/design/prototype
npm run build
```

## 17. 原生实现验证

- Semantic Dark/Light/High Contrast tokens、System/Light/Dark preference、English/简体中文 String Catalog 与 shared visible components 已落地。
- Application Sidebar、Host Rail/Tabs、Local Runtime subnav、table/inspector/drawer/modal 在 760/960/1180/1440 宽度与短窗矩阵通过 packaged 验证。
- Host/Security、Commands/Terminal、Remote Docker/Compose、Local Runtime、Snippets/Audit/Settings 已迁移到统一 presentation contracts；四条执行边界与 Gate 0–7 Core owner 未改变。
- 最终审计覆盖 Host、Docker、Local Runtime、Settings、200% text 与 destructive review；共享 modal scrim 一致性问题修复后无未解决 P0/P1/P2。
- 完整发布、integration、benchmark、runtime cleanup 与残余风险见 `docs/qa/gate8-integration-release-evidence.md`。
