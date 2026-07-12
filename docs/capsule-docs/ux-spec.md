---
version: alpha
name: Capsule-design-spec
description: |
  Capsule is a macOS-first control center for Apple `container`. The interface should feel like a native utility rather than a SaaS dashboard: compact sidebar navigation, split list/detail views, an inspector that exposes runtime truth, and sheets that make every mutation command previewable before execution. The visual system uses SF Pro, SF Mono for command surfaces, macOS system materials, 1px separators, small radii, and semantic status colors. The product memory point is not decorative UI; it is calm control, visible commands, and explicit destructive impact.

colors:
  window: "NSColor.windowBackgroundColor"
  sidebar: "NSVisualEffectView.sidebar"
  surface: "NSColor.controlBackgroundColor"
  surface-raised: "NSColor.textBackgroundColor"
  hairline: "NSColor.separatorColor"
  text-primary: "NSColor.labelColor"
  text-secondary: "NSColor.secondaryLabelColor"
  text-tertiary: "NSColor.tertiaryLabelColor"
  accent: "NSColor.controlAccentColor"
  success: "NSColor.systemGreen"
  warning: "NSColor.systemOrange"
  danger: "NSColor.systemRed"
  command-bg: "NSColor.textBackgroundColor"
  command-text: "NSColor.labelColor"

typography:
  page-title:
    fontFamily: "SF Pro"
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.25
    letterSpacing: 0
  section-title:
    fontFamily: "SF Pro"
    fontSize: 12px
    fontWeight: 600
    lineHeight: 1.3
    letterSpacing: 0
  table-body:
    fontFamily: "SF Pro"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: 0
  body:
    fontFamily: "SF Pro"
    fontSize: 13px
    fontWeight: 400
    lineHeight: 1.4
    letterSpacing: 0
  caption:
    fontFamily: "SF Pro"
    fontSize: 11px
    fontWeight: 400
    lineHeight: 1.35
    letterSpacing: 0
  command:
    fontFamily: "SF Mono"
    fontSize: 12px
    fontWeight: 400
    lineHeight: 1.45
    letterSpacing: 0

rounded:
  sm: 4px
  md: 6px
  card: 8px

spacing:
  xxs: 2px
  xs: 4px
  sm: 8px
  md: 12px
  lg: 16px
  xl: 24px

components:
  sidebar-item:
    height: 28px
    rounded: "{rounded.md}"
    typography: "{typography.body}"
  toolbar-button:
    height: 28px
    rounded: "{rounded.md}"
    typography: "{typography.body}"
  table-row:
    height: 32px
    typography: "{typography.table-body}"
  inspector-section:
    padding: "12px 0"
    borderTop: "1px solid {colors.hairline}"
  command-preview:
    backgroundColor: "{colors.command-bg}"
    textColor: "{colors.command-text}"
    typography: "{typography.command}"
    rounded: "{rounded.md}"
    padding: "10px 12px"
  metric-tile:
    backgroundColor: "{colors.surface}"
    rounded: "{rounded.card}"
    padding: "12px"
  danger-confirmation:
    backgroundColor: "{colors.surface-raised}"
    border: "1px solid {colors.danger}"
    rounded: "{rounded.card}"
    padding: "16px"
---

# UX 规格

> 状态：Historical source material。本文的系统控件、系统材料、980px 最小宽度和 Apple `container` 单一 IA 已被 `docs/design/00-design-system.md` 的 Precision Workbench 目标取代；保留本文仅用于追溯早期设计来源。

## Overview

Capsule 是 Apple `container` 的 macOS 原生 GUI。它不是 Docker Desktop 克隆，也不是把 CLI 命令粗暴包装成按钮；它的核心体验是让用户在一个安静、紧凑、可扫读的本机工具里完成容器日常操作，并在每次 mutation 前看见真实命令、影响对象和失败证据。

设计重点:

- macOS utility: sidebar、toolbar、split view、inspector、sheet、popover、status bar，优先使用系统控件与系统材料。
- Runtime truth: UI 状态来自 `container` CLI 或官方 API；失败、stale、unsupported 必须显式可见。
- Command transparency: run、build、pull、push、delete、prune、login、system start/stop 都显示可复制命令。
- Danger made visible: destructive action 必须展示影响范围、对象列表、不可逆性和阻止条件。
- Dense but calm: 表格和 inspector 是主界面；卡片只用于 Dashboard metric tiles、empty states 和 confirmation。

## 设计 Brief

产品: Apple `container` 的 macOS 原生控制台，暂名 `Capsule`。

目标用户: macOS Apple silicon 开发者，理解 container 基本概念，但希望减少命令记忆成本并保留 CLI 可回退性。

视觉方向: 系统级工具、安静、紧凑、可扫读；避免营销式首页、SaaS dashboard、大面积装饰渐变和浮夸卡片。

交互水平: MVP 需要完整可用。首屏 controls、toolbar actions、sheets、tabs、logs、terminal、filters、confirmation states 都要真实工作。

非目标: Kubernetes、Compose、远程主机、团队 RBAC、镜像市场、全量 Docker Desktop 替代。

## Information Architecture

主导航固定为 7 个入口:

1. Dashboard
2. Containers
3. Images
4. Volumes
5. Networks
6. Registries
7. System

辅助入口:

- Settings
- Command History
- Diagnostics
- Help

导航原则:

- `Dashboard` 只回答系统是否可用、当前资源概况和最近失败，不承载复杂配置。
- `Containers` 是默认工作区，使用 list/detail/inspector 三栏模型。
- `Images`、`Volumes`、`Networks`、`Registries` 维持同构资源管理体验。
- `System` 只处理 Apple `container` service、版本、诊断和本机约束。
- `Command History` 记录 GUI 执行过的 mutation commands，不记录 secret 原文。

## Layout System

### App Shell

- macOS native window，最小窗口宽度 980px。
- 左侧 sidebar 宽 220px 到 260px，使用系统 sidebar material。
- 顶部 toolbar 包含 current context title、search、refresh、primary action 和 overflow menu。
- 主区使用 list/detail split；列表保持高密度，详情以 inspector section 组织。
- 右侧 inspector 宽 360px 到 480px，可折叠。
- 底部 status bar 显示 service state、last refresh、CLI version 和 stale indicator。

### Density

- Sidebar item 高 28px。
- Table row 高 32px，running container 的 stats 刷新不能改变行高。
- Inspector section 使用 12px 纵向 padding 和 1px separator。
- Dashboard metric tile 使用 8px radius；页面 section 不做浮动 card。
- Toolbar icon button 使用 28px square hit target；重要 destructive action 不放主 toolbar 单击触发。

### Responsive Rules

- 980px 到 1179px: sidebar 保持，inspector 默认折叠为 detail drawer。
- 1180px 到 1439px: sidebar + list/detail + inspector 全部显示，隐藏低优先级表格列。
- >= 1440px: 展示完整表格列和 inspector。
- 表格列 MVP 固定优先级隐藏，不提供自定义列管理。
- 文本不随 viewport 缩放；长名称使用 middle truncation 并在 tooltip 展示完整值。

## Screen Specs

### Dashboard

目标: 一眼知道 Apple `container` 当前能否工作，以及哪些资源正在运行。

内容:

- System status: Running、Stopped、Error、Unsupported。
- CLI version。
- macOS version compatibility。
- Apple silicon check。
- Running containers count。
- Stopped containers count。
- Images count。
- Volumes count。
- Disk usage from `container system df` when available。
- Recent failures。
- Quick actions: Run Container、Build Image、Pull Image、Open Diagnostics。

布局:

- 顶部为 service health strip，显示状态、上次刷新、主操作和诊断入口。
- 下方用 compact metric tiles 展示 counts 与 disk usage。
- Recent failures 使用表格行，不使用大错误卡片堆叠。
- Quick actions 放在 toolbar 和 health strip 中，不做营销 CTA。

状态:

- Empty: 未安装或未启动 service。
- Healthy: service running，resources loaded。
- Degraded: 部分命令失败，仍可查看缓存但必须标注 stale。
- Unsupported: macOS 或 hardware 不满足要求。

### Containers

列表字段:

- Status
- Name / ID
- Image
- Ports
- CPU
- Memory
- IP / Domain
- Created
- Last action

Toolbar actions:

- Run
- Refresh
- Stop selected
- Delete selected
- Filter by status
- Search by name/image/port

Row actions:

- Start
- Stop
- Kill
- Restart if supported by adapter, otherwise stop plus start with visible command sequence
- Logs
- Exec
- Inspect
- Delete

Inspector tabs:

- Overview: status badge、image、command/entrypoint、ports、mounts、network、resources、labels、timestamps。
- Logs: streaming logs、pause/resume、follow toggle、timestamp toggle、search、copy selected、download logs。
- Terminal: default shell detection `/bin/sh` then `/bin/bash` then custom command、embedded terminal、Open in Terminal.app、copy exec command。
- Stats: CPU、memory、network IO、disk IO when available；sparkline optional for P1。
- Files: copy into container、copy out of container、reveal local mount source；MVP 可先做 copy dialogs，不做完整 file browser。
- Inspect JSON: pretty JSON viewer、search、copy path/value、copy full JSON。

Selection behavior:

- 单选时 inspector 展示完整 tabs。
- 多选时 inspector 展示 batch action summary，只允许 stop/delete 等可批量操作。
- Stale list 上禁止直接 destructive action；必须先 refresh impact 或进入 confirmation 后重新拉取对象。

### Run Container Sheet

分步结构:

1. Basics
2. Ports and networking
3. Files and volumes
4. Environment
5. Resources
6. Advanced
7. Review

Basics:

- Image input with recent images。
- Name。
- Command arguments。
- Interactive。
- TTY。
- Detach default on。
- Remove after stop toggle。

Ports and networking:

- Port publish rows: host IP、host port、container port、protocol。
- Network select。
- DNS fields hidden behind Advanced。

Files and volumes:

- Bind mount rows: host path、container path、read-only。
- Named volume select/create。
- tmpfs rows under Advanced。

Environment:

- Key/value table。
- Import `.env` file。
- Secret-looking values redacted in preview。

Resources:

- CPU stepper。
- Memory input with unit。
- shm size under Advanced。

Advanced:

- Platform。
- Architecture。
- User。
- Workdir。
- Entrypoint。
- Cap add/drop。
- Init toggle and init image。
- Kernel path。
- Rosetta。
- SSH agent forwarding。
- Read-only rootfs。
- Runtime handler。

Review:

- Full command preview。
- Validation warnings。
- Run button disabled until required fields valid。
- Copy command button。
- Secret-looking env、registry auth、build secrets 必须在 display command 中 redacted。

Validation:

- Required image missing: disable Run。
- Host port invalid or duplicate: show inline row error。
- Host path missing permission: show warning and explain required access。
- Unsupported capability: disable field and show source capability check。

### Images

列表字段:

- Repository
- Tag
- Image ID
- Size
- Created
- In use

Actions:

- Pull image。
- Build image。
- Tag。
- Push。
- Save。
- Load。
- Delete。
- Prune。
- Inspect。

Build Image flow:

- Context folder picker。
- Dockerfile/Containerfile picker。
- Tags table。
- Platform。
- Build args。
- Secrets。
- Target stage。
- Pull latest toggle。
- No cache toggle。
- Resource limits。
- Output mode。
- Streaming build output。
- Copy build command。

### Volumes

列表字段:

- Name
- Mountpoint/source when available
- Size when available
- Used by
- Created

Actions:

- Create。
- Inspect。
- Delete。
- Prune。

Deletion confirmation:

- 必须显示 used-by containers。
- Volume in use 默认阻止删除。
- 只有 CLI 支持 force 且用户明确确认时，才显示 force delete。

### Networks

列表字段:

- Name
- Driver/type when available
- Subnet
- Gateway
- Containers
- Created

Actions:

- Create。
- Inspect。
- Delete。
- Prune。

### Registries

内容:

- Known registry entries。
- Login/logout。
- Scheme policy note for local/private registries。
- Credential storage status，不显示 secret。

Interaction:

- Login sheet 使用 registry URL、username、password/token fields。
- Password/token 永远不进入 command history 原文。
- Logout confirmation 显示 registry host 和 credential store scope。

### System

内容:

- Service status。
- Start/stop service。
- CLI version。
- System logs。
- Disk usage。
- DNS settings。
- Properties when available。
- Diagnostics export。

Dangerous actions:

- `system stop` 必须说明会影响 running containers。
- Stop confirmation 显示当前 running containers count 和对象列表。
- Uninstall/update 不进 MVP。

## Component Specs

### Command Preview

用途: 所有 mutation sheet、confirmation、command history 和 error panel。

规则:

- 使用 SF Mono 12px。
- 支持 horizontal scroll，不自动换行破坏 argv 可读性。
- 默认展示 redacted display command。
- 提供 Copy Command。
- 执行后显示 exit code、duration、timestamp。
- 如果 preview 与实际 argv 不一致，必须视为 bug。

### Status Badge

状态:

- Running: green dot + `Running`。
- Stopped/Exited: gray dot + actual status。
- Error: red dot + `Error`。
- Stale: warning icon + `Stale`。
- Unsupported: warning icon + `Unsupported`。
- Unknown: gray icon + `Unknown`。

规则:

- 不只靠颜色传达状态。
- Badge 文案必须来自 normalized runtime status 或明确 fallback 为 `Unknown`。
- Tooltip 显示 last observed time 和 source command。

### Inspector Section

结构:

- Section title。
- Key/value rows 或 small table。
- Empty value 使用 `Not reported by container CLI`，不要留空。
- 可复制字段用 trailing copy icon。
- 原始 JSON 不混入 Overview，放在 Inspect JSON tab。

### Destructive Confirmation

必须包含:

- 动作名和对象名。
- 影响对象列表。
- 是否不可逆。
- 将执行的 command preview。
- 阻止条件或 force 条件。
- Cancel 为默认焦点；destructive button 不做默认焦点。

示例标题:

- `Delete container web?`
- `Prune unused images?`
- `Stop container service?`

### Empty State

No containers:

- Title: `No containers`
- Actions: Run Container、Pull Image
- Helper: 显示一个可复制的 `container run` 示例。

Service stopped:

- Title: `Container service is stopped`
- Action: Start Service
- Helper: 展示将执行 `container system start`。

Unsupported system:

- Title: `This Mac is not supported`
- Helper: 显示实际 macOS version、architecture、required condition。

## Interaction Model

### Operation Lifecycle

```mermaid
flowchart TD
  A["User action"] --> B["Build intent"]
  B --> C["Detect capability"]
  C --> D["Plan command"]
  D --> E["Preview command"]
  E --> F{"Needs confirmation?"}
  F -->|No| G["Execute"]
  F -->|Yes| H["Show impact + command"]
  H --> G
  G --> I["Stream output"]
  I --> J["Parse result"]
  J --> K["Refresh affected resources"]
  K --> L{"Refresh succeeded?"}
  L -->|Yes| M["Show confirmed result"]
  L -->|No| N["Show stale result + diagnostics"]
```

### Keyboard

- `Cmd+R`: refresh。
- `Cmd+N`: run container。
- `Cmd+B`: build image。
- `Cmd+F`: search current list。
- `Cmd+K`: command palette。
- `Space`: quick inspect selected row。
- `Return`: open default detail。
- `Cmd+Backspace`: delete selected with confirmation。

### Command Palette

MVP entries:

- Run Container
- Build Image
- Pull Image
- Start Service
- Open Diagnostics
- Open Command History
- Copy Selected Command
- Refresh Current View

规则:

- Palette 只显示当前 capability 可执行或可解释禁用原因的命令。
- Destructive action 可以搜索到，但触发后必须进入 confirmation。

## Error Design

错误面板必须包含:

- Human summary。
- Command。
- Exit code。
- stderr。
- Retry action if safe。
- Copy diagnostics。

不要把 CLI 错误改写到失真。先展示原始错误，再给解释。

错误分类:

- Capability missing: 命令或 flag 不支持。
- Service unavailable: service stopped 或 unreachable。
- Permission denied: host path、Keychain、system action 权限不足。
- Parse failed: stdout/stderr 无法解析，保留 raw output。
- Refresh failed: operation 可能已执行，但状态确认失败，必须标记 stale。

文案例子:

- Good: `Container stopped, but refresh failed. The list may be stale.`
- Good: `Delete failed. container returned exit code 1.`
- Bad: `Something went wrong.`
- Bad: `All set.`

## Visual Language

### Colors

- Background: macOS system window background。
- Sidebar: system sidebar material。
- Surface: system control background。
- Text: system primary/secondary/tertiary label。
- Accent: system accent color。
- Success: system green。
- Warning: system orange。
- Danger: system red。
- Command surfaces: system text background with SF Mono。

### Typography

- App font: SF Pro。
- Monospace: SF Mono only for command preview、terminal、logs、JSON and raw output。
- Sidebar label: 13px。
- Table text: 12px to 13px。
- Inspector section title: 12px semibold。
- Page title: 17px semibold。
- Do not use viewport-scaled type。
- Letter spacing: 0。

### Iconography

- 使用 SF Symbols 或 macOS native toolbar item。
- Icon-only buttons 必须有 tooltip 和 accessibility label。
- Destructive icon 使用系统 trash/xmark/shield variants，不自绘图标。
- Status icon 配合文字，不独立表达状态。

### Surfaces

- 页面 section 不做浮动卡片。
- Cards 仅用于 Dashboard metric tiles、empty states、confirmation panels。
- Radius 最大 8px，常规 controls 4px 到 6px。
- 不使用 shadows、gradient orbs、bokeh、装饰插画。
- 分隔依赖 1px system separator 和 spacing。

## Accessibility

- 所有 icon-only buttons 必须有 accessibility label 和 tooltip。
- Logs、terminal、command preview 和 JSON viewer 支持文本选择。
- Status 不仅靠颜色，必须有文字。
- Dangerous confirmation 支持键盘导航，但默认焦点不能落在 destructive button。
- 表格支持 VoiceOver 读出 column header 和 cell content。
- Long-running operation 必须有 progress text 和 cancellable state。
- Error panel 的 stderr 区域可复制，不能只放在 toast。

## Copywriting

原则:

- 短句。
- 具体对象名。
- 不说“成功了”除非命令 exit code 为 0 且状态刷新确认。
- 不说“可能”，要显示来自 CLI 的实际状态或明确 `Unknown`。
- 不用营销词，不使用“优化中”“魔法”“智能”等无法回指命令的文案。

示例:

- Good: `Delete container web? This cannot be undone.`
- Good: `This command will stop 3 running containers.`
- Good: `Not reported by container CLI.`
- Bad: `Something went wrong.`
- Bad: `Optimizing your containers.`

## Implementation Notes

### SwiftUI Mapping

- `NavigationSplitView`: sidebar + content shell。
- `Table`: resource lists with selection and sort descriptors。
- `Inspector` 或 trailing split pane: resource detail。
- `Sheet`: run/build/pull/login/create flows。
- `Popover`: filters、small menus、quick settings。
- `TextEditor` or terminal bridge: logs、terminal、JSON viewer。
- `ToolbarItemGroup`: refresh、search、primary action、overflow。

### State Requirements

- Every screen needs loading、empty、ready、stale、error states。
- Mutation operation needs idle、planning、awaiting confirmation、running、refreshing、confirmed、failed states。
- Logs/build output are stream-scoped and must stop when tab closes or resource changes。
- UI success requires both command exit code 0 and affected resource refresh, except actions where CLI has no read-back; those must be labeled `Command completed, refresh unavailable`。

### Design QA Checklist

- The first viewport shows product utility immediately: sidebar, resource list, inspector, and command-aware action。
- No page reads like a landing page。
- Destructive actions cannot be executed from a stale list without revalidation。
- Every mutation path has command preview and copy command。
- Error panels show command, exit code, stderr and diagnostics copy。
- Long names, image tags, ports and paths do not resize rows or overlap controls。
- Light/dark mode both use system colors, not hard-coded one-off palette values。
