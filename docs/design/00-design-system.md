# 设计系统

状态：Draft  
最后更新：2026-07-08

## 视觉原则

Hostlight 应该像一个冷静、可信、信息密度高的 macOS 原生服务器工作台。

关键词：

- Native Mac utility。
- Dark-first, light-capable。
- Dense but calm。
- Terminal-grade precision。
- Observable infrastructure。
- Command palette speed。

界面是工具，不是营销页。第一屏必须是可用工作台，不出现 hero、宣传文案或空洞欢迎页。

## 概念图使用边界

- `docs/images/` 用于布局、密度、层级和交互方向参考，不是安全或功能范围的规范来源。
- 文档正文与概念图文字冲突时，以 `docs/CONTEXT.md`、产品、安全和工程文档为准。
- `08-add-host-credentials.png` 与 `10-audit-settings.png` 中任何 Keychain、System SSH 或旧 Credential Source 文案均已废弃；实现必须显示 Hostlight Encrypted Credential Vault。

## 色彩

Dark mode 默认：

| Token | Hex | 用途 |
|---|---|---|
| `bg.canvas` | `#0B0D10` | 主窗口背景 |
| `bg.sidebar` | `#101318` | sidebar / groups |
| `bg.panel` | `#151922` | Host List / Detail panels |
| `bg.elevated` | `#1B202A` | popover、command palette、modal |
| `border.subtle` | `#252B36` | 面板分隔线 |
| `border.strong` | `#394150` | active/focus 边界 |
| `text.primary` | `#F2F5F8` | 主文本 |
| `text.secondary` | `#A7B0BD` | 次级文本 |
| `text.muted` | `#687282` | 元数据 |
| `accent.primary` | `#66E3B4` | 主行动、在线、选中 |
| `accent.blue` | `#68A8FF` | SFTP、链接 |
| `accent.purple` | `#A78BFA` | Command Snippet |
| `status.warning` | `#F6C65B` | 警告 |
| `status.danger` | `#FF6B6B` | 错误和危险动作 |
| `status.paused` | `#9AA4B2` | 暂停和未知 |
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

规则：

- 红色只用于异常、失败、危险确认。
- 绿色只用于在线、成功、主 CTA。
- Docker 用 cyan 点缀，不把整个 Docker 区域染蓝。
- 文件传输使用 blue，命令使用 purple，帮助用户建立模块记忆。

## 字体

默认使用 Apple 系统字体。

| Role | Font | Size | Weight |
|---|---|---:|---:|
| Window title | SF Pro Display | 17 | 600 |
| Section title | SF Pro Text | 13 | 600 |
| Body | SF Pro Text | 13 | 400 |
| Label | SF Pro Text | 11 | 500 |
| Metadata | SF Pro Text | 11 | 400 |
| Terminal | SF Mono | 13 | 400 |
| Metric number | SF Mono | 12 | 500 |

规则：

- 不使用 viewport-based font scaling。
- 字距保持 0。
- 表格和指标数字用 SF Mono。
- 详情页标题不能 hero 化。

## 布局

主窗口三栏：

```text
Sidebar 220px | Host List 360px | Detail flexible min 640px
```

最小窗口：900x620。

Sidebar：

- Workspaces、Groups、Tags、Smart Views。
- Smart Views：All Hosts、Unhealthy、Transfers、Recent Commands、Favorites。
- 底部：Settings、Audit Log。

Host List：

- Host row 固定高度 72px。
- 显示 status dot、host name、tags、hostname、environment、latency、CPU、memory、disk、Docker badge、transfer badge、last updated。

Detail：

- 顶部固定 Host header。
- 快捷按钮：Connect Terminal、Upload、Run Command、Refresh。
- 右侧菜单：Edit、Duplicate、Delete、Audit。
- Tabs：Overview、Docker、Files、Commands、Terminal、Audit。

## 组件规则

- 图标按钮优先使用 SF Symbols 或项目选定 icon library。
- 文本按钮只用于明确命令，例如 `Connect`、`Run`、`Upload`。
- Destructive 按钮默认 outline，确认弹窗内才可红色实心。
- 圆角 6px，toolbar icon button 28x28。
- Overview 使用 unframed sections，不做卡片套卡片。
- Host row selected 状态使用 `bg.elevated` 和左侧 3px `accent.primary`。
- unhealthy 不整行染红，只在 status dot、异常 badge 和指标处标红。

## 关键屏幕

- Host list overview。
- Host detail / status。
- Docker management。
- SFTP dual-pane file transfer。
- Quick command block output。
- Command palette。
- Add Host / credentials flow。
- Known Host Verification flow。
- Audit Log。
- Settings。

Add Host / credentials flow 必须提供：

- Password。
- Private Key。
- Private Key + Passphrase。
- `Save passphrase in encrypted Vault` 的显式选择，默认不静默保存。
- Vault locked 时先显示 unlock flow，不把解锁失败伪装为 SSH authentication failure。

Settings 必须显示：

- Credential Storage：Hostlight Encrypted Credential Vault。
- Vault lock 状态、Lock Now、Change Master Password。
- 明确说明 Hostlight 不使用 Apple Keychain，master password 无法由系统恢复。

## 交互规则

- 所有远程动作必须显示执行中、成功、失败状态。
- 高风险动作必须确认。
- 命令运行中可以取消。
- SFTP 队列不阻塞其他操作。
- Docker restart 后自动刷新容器状态。
- Offline Host 的详情显示 Last-Known View，不显示空白。
- `⌘R` 刷新当前 Host，`⌘⇧R` 刷新当前列表。
- `⌘U` 打开上传，`⌘K` 打开 Command Palette。

## 错误和空状态

首次空状态只保留最小引导：

- Add Host。
- Import SSH Config。

连接失败必须显示阶段：

- DNS。
- TCP。
- SSH handshake。
- Auth。
- Known hosts。
- Remote Probe。

Docker 无权限必须说明当前用户无法访问 Docker socket，不自动执行权限修改。

SFTP 失败必须区分路径、权限、剩余空间、连接中断等类别。
