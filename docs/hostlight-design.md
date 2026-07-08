# Hostlight DESIGN.md

日期：2026-07-08  
参考结构：VoltAgent/awesome-design-md 的 DESIGN.md 模式，包括视觉主题、色彩、字体、组件、布局、深度、响应式、Do/Don't、Agent Prompt Guide。  
参考产品：Warp、Linear、Raycast、Termius、ServerCat、Royal TSX、Prompt。

## 1. Visual Theme & Atmosphere

Hostlight 应该像一个冷静、可信、信息密度高的 macOS 原生服务器工作台。

关键词：

- Native Mac utility
- Dark-first, light-capable
- Dense but calm
- Terminal-grade precision
- Observable infrastructure
- Command palette speed

视觉参考拆解：

- Warp：深色 IDE 感、命令按 block 分组、输出有结构。
- Linear：极简、边界克制、信息层级精确。
- Raycast：命令面板效率、搜索优先、暗色 chrome。
- Termius：host/group/vault 的连接资产感。
- ServerCat：状态指标和 Docker 信息要能快速扫读。
- Royal TSX：详情 dashboard 和任务/凭据/网关的专业感。
- Prompt：macOS 原生、少装饰、文本渲染干净。

氛围规则：

- UI 是工具，不是营销页。
- 第一屏必须是可用工作台，不要 hero、宣传文案或空洞欢迎页。
- 服务器列表必须可扫描，详情必须可行动。
- 用颜色表达状态，不用大面积品牌色铺满界面。

## 2. Color Palette & Roles

Dark mode 为默认。

| Token | Hex | 用途 |
|---|---|---|
| `bg.canvas` | `#0B0D10` | 主窗口背景 |
| `bg.sidebar` | `#101318` | macOS sidebar / groups |
| `bg.panel` | `#151922` | host list / detail panels |
| `bg.elevated` | `#1B202A` | popover、command palette、modal |
| `border.subtle` | `#252B36` | 面板分隔线 |
| `border.strong` | `#394150` | active/focus 边界 |
| `text.primary` | `#F2F5F8` | 主文本 |
| `text.secondary` | `#A7B0BD` | 次级文本 |
| `text.muted` | `#687282` | 元数据 |
| `accent.primary` | `#66E3B4` | 主行动、在线、选中 |
| `accent.blue` | `#68A8FF` | 文件/SFTP、链接 |
| `accent.purple` | `#A78BFA` | 命令/snippet |
| `status.warning` | `#F6C65B` | 警告 |
| `status.danger` | `#FF6B6B` | 错误/危险动作 |
| `status.paused` | `#9AA4B2` | 暂停/未知 |
| `docker.cyan` | `#4DD0E1` | Docker 容器 |

Light mode：

| Token | Hex |
|---|---|
| `bg.canvas` | `#F6F7F9` |
| `bg.sidebar` | `#ECEFF3` |
| `bg.panel` | `#FFFFFF` |
| `bg.elevated` | `#FFFFFF` |
| `border.subtle` | `#D9DEE7` |
| `text.primary` | `#101318` |
| `text.secondary` | `#4E5968` |

颜色规则：

- 红色只用于异常、失败、危险确认。
- 绿色只用于在线/成功/主 CTA，避免满屏绿色。
- Docker 使用 cyan 点缀，不要把整个 Docker 区域染蓝。
- 文件传输使用 blue，命令使用 purple，帮助用户建立模块记忆。

## 3. Typography Rules

默认使用 Apple 系统字体。

| Role | Font | Size | Weight | 用途 |
|---|---|---:|---:|---|
| Window title | SF Pro Display | 17 | 600 | 当前 group / host |
| Section title | SF Pro Text | 13 | 600 | Status / Docker / Files / Commands |
| Body | SF Pro Text | 13 | 400 | 普通 UI 文本 |
| Label | SF Pro Text | 11 | 500 | 指标标签、表头 |
| Metadata | SF Pro Text | 11 | 400 | 时间、路径、状态 |
| Terminal | SF Mono | 13 | 400 | terminal 和 command output |
| Metric number | SF Mono | 12 | 500 | CPU、内存、延迟、端口 |

规则：

- 不使用 viewport-based font scaling。
- 字距保持 0。
- 表格/指标数字用 SF Mono，提升可比性。
- 详情页内标题不要 hero 化；这是操作台，不是落地页。

## 4. Layout Principles

主窗口使用三栏：

```text
Sidebar 220px | Host List 360px | Detail flexible min 640px
```

### Sidebar

- Workspaces / Groups / Tags / Smart Views。
- Smart Views：All Hosts、Unhealthy、Transfers、Recent Commands、Favorites。
- 底部：Settings、Audit Log。

### Host List

每个 host row 固定高度 72px。

Row 内容：

- 左：status dot + host name + tags。
- 中：hostname / environment。
- 右：latency、CPU、memory、disk mini bars。
- 底：Docker badge、transfer badge、last updated。

### Detail

详情页顶部固定 host header：

- host name、环境、在线状态、latency。
- 快捷按钮：Connect Terminal、Upload、Run Command、Refresh。
- 右侧 danger/menu：Edit、Duplicate、Delete、Audit。

详情主体为 tabs：

- Overview
- Docker
- Files
- Commands
- Terminal
- Audit

Overview 使用 unframed sections，不要卡片套卡片。

## 5. Component Stylings

### Buttons

- 图标按钮优先使用 lucide 或 SF Symbols 对应图标。
- 文本按钮只用于明确命令：`Connect`、`Run`、`Upload`。
- destructive 按钮默认 outline，确认弹窗内才红色实心。
- 圆角 6px，toolbar icon button 28x28。

### Host Row

- 默认背景透明。
- hover：`bg.panel` 加 1px border。
- selected：`bg.elevated` + 左侧 3px `accent.primary`。
- unhealthy：不要整行红色，只在 status dot、异常 badge、指标处标红。

### Status Metrics

- 使用 compact metric tiles，但不要作为大卡片堆砌。
- 每个 metric：label、value、tiny sparkline 或 bar。
- 指标状态使用语义色和 tooltip 说明阈值。

### Docker Table

列：

- Name
- Image
- Status
- Health
- CPU
- Memory
- Ports
- Actions

Action icon：

- start：play
- stop：square
- restart：rotate-cw
- logs：file-text
- inspect：info

容器状态：

- running：green
- exited：muted
- unhealthy：red
- restarting：yellow

### Files / SFTP

参考 Termius 的 SFTP 体验，但更桌面化：文件浏览、拖拽传输、传输队列、冲突处理都在同一个 host detail 内完成。

双栏文件管理：

- 左 local，右 remote。
- 顶部 breadcrumb。
- 拖拽目标区域只在拖拽时高亮。
- 底部 transfer queue 可折叠。
- 覆盖冲突用 modal，显示 size、mtime、path。

### Command Blocks

参考 Warp 的 block-based output：

- header：command、host、duration、exit code。
- body：stdout/stderr mono text。
- footer：copy、rerun、save as snippet。
- 失败 block 左侧红线，成功 block 左侧绿线。

### Command Palette

快捷键：`⌘K`

搜索范围：

- Hosts
- Commands
- Files recent paths
- Docker actions
- Settings

列表项显示 icon、title、subtitle、keyboard shortcut。

## 6. Depth & Elevation

Hostlight 的深度要轻：

- 主区域靠分隔线，不靠大阴影。
- popover/modal 可使用 1 层阴影。
- 不使用大面积 blur/orb/gradient。
- macOS toolbar 可使用轻微 material，但内容区保持清晰。

Shadow：

```css
--shadow-popover: 0 12px 32px rgba(0,0,0,0.32);
--shadow-modal: 0 24px 80px rgba(0,0,0,0.45);
```

## 7. Interaction Rules

- 所有远程动作必须显示执行中、成功、失败状态。
- 高风险动作必须确认。
- 命令运行中可以取消。
- SFTP 队列不阻塞其他操作。
- Docker restart 后自动刷新容器状态。
- offline host 的详情页显示上次 snapshot，不显示空白。
- `⌘R` 刷新当前 host，`⌘⇧R` 刷新当前列表。
- `⌘U` 打开上传，`⌘K` 打开命令面板。

## 8. Empty / Error States

首次空状态：

- 只显示最小引导：Add Host、Import SSH Config。
- 不放长介绍文案。

连接失败：

- 显示阶段：DNS、TCP、SSH handshake、auth、known_hosts、command probe。
- 给可执行建议，如 “Check key passphrase” 或 “Host key changed”。

Docker 无权限：

- 明确显示：当前用户无法访问 Docker socket。
- 给出只读解释和修复建议，但不自动执行权限修改。

SFTP 失败：

- 显示路径、权限、剩余空间、连接中断等分类。

## 9. Responsive Behavior

macOS 桌面优先：

- 最小窗口：900x620。
- 小宽度时 sidebar 可折叠。
- host list 最小 300px。
- detail tabs 横向保留，不换成移动端底部 tab。
- 所有固定格式 UI 必须有稳定高度，避免刷新时跳动。

## 10. Do's And Don'ts

Do:

- 保持高密度，但留出清晰分隔。
- 让每个状态都能直接行动。
- 使用真实路径、真实命令、真实错误。
- 默认安全，本地优先。
- 保留 macOS 原生菜单、快捷键、toolbar 习惯。

Don't:

- 不做营销首页。
- 不使用大面积渐变、装饰光球、拟物服务器插画。
- 不把每个模块都塞进大圆角卡片。
- 不隐藏危险命令的真实内容。
- 不用 silent fallback 假装状态正常。
- 不把 Docker destructive action 做成一键按钮。

## 11. Agent Prompt Guide

构建 Hostlight UI 时使用以下提示：

> Build a macOS-native dark-first SSH server workspace called Hostlight. The UI is a dense three-column desktop app: sidebar, host list, host detail. It combines Linear-like precision, Warp-like command blocks, Raycast-like command palette speed, Termius-like host organization, and ServerCat-like status/Docker visibility. No marketing hero. The first screen is the usable app. Use semantic status colors sparingly, SF Pro/SF Mono typography, 6px radius, stable row heights, and clear remote-action states.

关键屏幕：

- Host list overview
- Host detail / status
- Docker management
- SFTP dual-pane file transfer
- Quick command block output
- Command palette
- Add host / credentials flow
- Audit log

## 12. Example First Screen

```text
┌────────────────────┬────────────────────────────┬──────────────────────────────────────────────┐
│ Workspaces         │ Hosts                       │ prod-api-01                                  │
│                    │                             │ Online  28ms  Ubuntu 24.04  Docker OK       │
│ All Hosts          │ ● prod-api-01               │ [Terminal] [Upload] [Run] [Refresh]         │
│ Unhealthy          │   api.internal              │                                              │
│ Transfers          │   CPU 38  MEM 61  DISK 72   │ Overview | Docker | Files | Commands | Audit │
│ Recent Commands    │                             │                                              │
│                    │ ● staging-web-02            │ CPU          Memory        Disk              │
│ Tags               │   staging.internal          │ 38%          61%           72%               │
│ prod               │   CPU 12  MEM 44  DISK 51   │                                              │
│ staging            │                             │ Docker                                       │
│ homelab            │ ! media-node                │ 12 running  1 unhealthy                      │
│                    │   disk warning              │                                              │
│ Settings           │                             │ Recent command blocks                        │
└────────────────────┴────────────────────────────┴──────────────────────────────────────────────┘
```
