# Capsule UI/UX 设计系统

状态：Current UI Baseline
最后更新：2026-07-11

## 设计目标

Capsule 是冷静、可信、信息密度高的 macOS 原生基础设施工作台。当前实现是设计 source of truth；来源概念图和 `docs/capsule-docs/ux-spec.md` 只为未来模块提供原则，不得覆盖已经落地的布局和交互事实。

关键词：Native Mac utility、dense but calm、host context、runtime truth、visible impact、explicit failure。

## 当前窗口结构

当前 `WorkspaceView` 使用水平三栏：

```text
Sidebar 220px | Host List 320–420px | Detail flexible, min 360px
```

- Window minimum：`900x620`。
- Default size：`1220x760`。
- Sidebar：固定 220px。
- Host List：ideal 360px，范围 320–420px。
- Detail：占用剩余空间。
- Host row：72px。

当前 Sidebar：

- 产品名与 `SAFE HOST VISIBILITY` 范围标签。
- All Hosts、Unhealthy。
- Vault 状态与入口。
- Audit Log、Settings。

当前 Detail：

- Host header、Refresh、Edit/Delete menu。
- Command 与 Terminal 入口；Terminal 以独立 sheet 保持 Host identity、address、request ID 和 connection state 可见。
- Last-Known failure banner。
- Overview metrics 与字段级错误。
- Connection metadata。

## 当前视觉 token

以下值来自 `WorkspaceView.swift` 的 `Theme`：

| Token | Value | 用途 |
| --- | --- | --- |
| `canvas` | `#0B0D10` 近似 | 主详情背景 |
| `sidebar` | `#101318` 近似 | Sidebar |
| `panel` | `#151922` 近似 | List panel |
| `elevated` | `#1B202A` 近似 | selected row、sheet surface |
| `border` | `#252B36` 近似 | separator/border |
| `primaryText` | `#F2F5F8` 近似 | 主文本 |
| `accent` | `#66E3B5` 近似 | 主行动、healthy、selected |
| `warning` | `#F6C65B` 近似 | warning、missing Vault |
| `danger` | `#FF6B6B` 近似 | offline、failure、destructive |

规则：

- 红色只表示错误、offline 或 destructive impact。
- 绿色表示 healthy、成功或主要行动，不承担装饰用途。
- unknown 使用 secondary，不伪装成 healthy。
- selected row 使用 elevated background + 左侧 3px accent bar。
- 不整行渲染危险色。

## 字体与密度

- 默认 SF Pro；指标、latency、command/JSON surfaces 使用 monospaced design / SF Mono。
- Section/body 基准 13pt，metadata 10–11pt。
- 标题保持工具级层次，不使用 hero typography。
- 固定密度优先于响应式放大；小窗口通过缩减内容或明确最小尺寸处理。

## 当前组件规则

- 使用 SwiftUI、SF Symbols、system sheet、alert、confirmation dialog。
- Primary action 使用 bordered prominent + accent tint。
- More actions 使用 menu，不堆满 header。
- Overview 使用轻量 section 和 adaptive metric grid，不做卡片套卡片。
- 空状态使用 `ContentUnavailableView`，说明下一步和 Vault 前置条件。
- startup blocker 覆盖工作台并阻止写入，不以空数据继续。
- Vault、Known Host 和 passphrase 使用独立 sheet，避免把安全决策塞进通用 alert。

## 当前状态设计

- Loading：局部 `ProgressView`，保留工作区结构。
- Empty：说明为什么为空和可执行下一步。
- Offline：保留 Last-Known 数据，同时显示 failure message 与 sampled time。
- Unknown：字段显示 `Unknown` / `—` 并提供字段级原因。
- Destructive：Delete Host 使用 confirmation dialog，说明 snapshot、trusted key 和可选 credential 影响。

## 目标信息架构

状态：Local Containers Gate 5–7、Remote Docker/Compose 与核心三栏导航 `Verified`；SFTP 等后续入口仍为 `Planned`

当前功能沿用相同三栏心智模型，不新建相互割裂的 dashboard shell：

```text
Sidebar context navigation | Host / Resource List | Inspector / Detail
```

顶层 Sidebar 入口：Servers、Local Containers、Audit、Settings；Local Runtime History 位于 Local Containers 上下文内。

Server 上下文：

- Host Overview：status、connection、Last-Known、Refresh。
- Commands：Command Snippets 与 Command Blocks。
- Terminal：该 Host 的 Interactive SSH Terminal sessions。
- Docker：containers、images、Compose projects。

Local Containers 上下文：

- Dashboard、Containers、Images、Volumes、Networks、Registries、System、Runtime Version、Diagnostics。

Resource List：

- 稳定扫描字段、search/filter、status、stale time。
- selection 驱动右侧 detail，不为每项默认打开新窗口。

Inspector / Detail：

- Host Overview、command output、terminal、logs、stats、inspect JSON、dependencies、actions。
- mutation action 固定展示 Command Preview。
- destructive action 固定展示 Destructive Impact。
- structured failure panel 展示 command、exit status、stderr、copy/open-in-Terminal。

Host selection 必须持续可见，避免用户在多个远端 Server 之间执行 Docker/Compose 或 Command Snippet 时失去目标上下文。

## 当前 Remote Command 与 Terminal

状态：Remote Command 与 Interactive SSH Terminal `Verified`

- Command Snippet 从 Host detail 或 Commands 入口发起，执行前固定显示目标 Host、渲染命令、变量和风险。
- Command Block 使用 monospaced surface 分离 command、stdout、stderr 和 exit status，不把输出混成聊天气泡。
- Interactive SSH Terminal 是独立 PTY surface，必须显示 Host identity 和连接状态；不能用单次命令输出控件伪装终端。
- Terminal 提供 Disconnect、终态后的显式 Reconnect、bounded paste confirmation、truncation/Audit warning 和结构化 outcome。
- Open in Terminal 先显示系统 SSH 使用独立 trust/credential environment 的边界提示；handoff 不含 Vault secret。
- `apt update` 等可能改变系统状态的 snippet 不使用“一键无确认”交互。

## 当前 Remote Docker 与 Compose

状态：`Verified`

- Docker 入口位于选定 Host 上下文内，不与 Local Containers 列表混排。
- Containers、Images、Compose Projects 使用 resource list + detail；每页持续显示 Host badge。
- Compose action 以 project 为影响边界，`down`、remove volumes、recreate 等选项必须列出 services、containers、networks 和 volumes。
- Docker daemon unavailable、permission denied、Compose unavailable 和 stale snapshot 使用不同 blocked/error state。

## 当前 mutation sheet 合同

Run、build、delete、prune、login、Compose mutation、system operation 和 Apple `container` update 统一采用：

1. 输入与 validation。
2. 影响对象或 capability requirements。
3. 由 command model 生成的完整 preview。
4. secret redaction 提示。
5. 执行状态、取消和结构化结果。

禁止 view 自行拼 command string；preview 与执行 argv 必须同源。

Apple `container` 安装/更新 sheet 还必须显示 current/target version、官方来源、权限请求、service interruption、running container impact 和更新后验证状态；禁止后台静默更新。

## Keyboard 与 macOS 行为

当前：`⌘R` 刷新当前 Host/Local Runtime，`⇧⌘L` 切换到 Local Runtime，`⌘.` 取消当前 Local Runtime 操作；Quit 经过统一 cleanup。

- Local Runtime 主要操作使用 app commands、标准 Button/confirmation 与 accessibility identifier。
- Volume path handoff 提供 Reveal in Finder 与 Open in Terminal；只接受已验证 absolute path，不包含 secret 或任意 shell command。
- 独立后台 menu-bar status item 与 Command Palette 不属于 Gate 7 已验证范围。

## 概念图边界

`docs/images/` 记录早期功能方向，不是当前 UI 证据；SFTP 仍为 `Planned`。Command/Terminal、Remote Docker/Compose 与 Gate 5–7 Local Runtime UI 必须分别以当前 SwiftUI 实现和 Gate evidence 为准；概念图不能扩大已交付范围。SSH 凭据入口必须显示 Capsule Encrypted Credential Vault；Apple registry secret 则由 Apple CLI Keychain 独占，二者不得混写。
