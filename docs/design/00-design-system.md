# Capsule 原生设计系统

状态：Active
最后更新：2026-07-13
职责：定义生产 SwiftUI 应用的视觉、布局、交互、状态和辅助功能合同。

## 设计原则

- **Native calm**：使用 macOS scene、window、sheet、menu、keyboard 和 focus 行为。
- **Truth first**：target、sample time、capability、failure 和 destructive impact 始终可见。
- **Dense but readable**：工作台保持紧凑层级，但支持系统文字缩放和窗口 resize。
- **One component language**：同类 control、status、failure、modal 和 table 使用共享 Capsule primitive。
- **No mock success**：空数据、不可用、Last-Known、partial 和 failure 不用占位成功状态代替。

## Design System owner

`Sources/CapsuleApp/DesignSystem/` 拥有：

- semantic palette、typography、spacing、radius、size、motion；
- button、icon button、field、search、select、toggle、segmented control；
- status badge、failure surface、panel、table、modal、sheet；
- appearance/language/sidebar preference key；
- Capsule brand mark。

Feature View 可以组合 primitive，不得复制一套视觉 token 或退回默认 `Form`/system alert 形成第二语言。

## Appearance 与语言

- Appearance 支持 System、Light、Dark；颜色使用 semantic role，不直接在 feature View 写固定 RGB。
- English 与简体中文来自 `Localizable.xcstrings`。
- Sheet/presentation boundary 必须显式继承 active Locale，不能回落为 English。
- Theme 切换不能替换 Terminal session/contents；Terminal ANSI role 必须保持可区分。

## Workspace 响应式合同

Window breakpoint 来自当前 geometry，不持久化；sidebar expand/collapse 是用户 preference。

| 宽度 | Application Sidebar | Context navigation |
|---|---|---|
| `>= 1440` | expanded 216px labels；collapsed 68px icons | 304px docked rail |
| `1180...1439` | expanded 216px；collapsed 68px | 276px docked rail |
| `961...1179` | expanded 216px；collapsed 68px | 260px docked rail |
| `760...960` | 58px icon rail；expanded labels 用 rail 右侧 overlay | Host/Local Runtime 使用 drawer |

Logo 是固定 expand/collapse control；icon center 不因 sidebar 状态移动。窄屏 overlay 不覆盖 icon rail，Escape/scrim 可关闭。

Host selection、runtime truth 和 execution state 始终属于 `AppModel`；View 只持有 drawer、tab、sheet、overlay 等 presentation state。

## Workbench 结构

各 feature 使用同一信息层级：

1. Header：title、target identity、capability/sample/status、primary action。
2. Navigation/filter：typed tab、search、scope filter。
3. Main content：table/list/card，明确 loading/empty/error。
4. Detail/inspector：宽屏 split、窄屏 overlay。
5. Review/outcome：target、preview、impact、confirmation、typed result。

Remote Docker、Local Runtime、Commands、Terminal、Snippets、Audit 和 Settings 可以使用不同领域数据，但不发明不同状态语言。

## Control 合同

- Field、Search、Select 使用 36px control height。
- 自定义 select 隐藏 system menu indicator，只显示一个 chevron。
- Plain button 和 tappable row 必须声明完整 `contentShape`。
- Icon-only control 必须有 accessibility label、help 和稳定 identifier。
- 键盘 focus 可见；不依赖默认蓝色 focus effect 破坏自定义 chrome。
- Disabled state 同时使用颜色、opacity/shape 和可访问性语义，不能只靠颜色。

## Sheet 与 Modal

- Standalone sheet 保持设计宽度、合理 min/initial height，并允许垂直 resize。
- `CapsuleModal` 拥有滚动，短窗口下 footer/action 仍可到达。
- Window configurator 只负责已批准的 AppKit sheet/window 边界。
- Destructive review 隐藏背景 accessibility，初始 focus 指向安全操作；取消/Escape 恢复调用方 focus。
- Modal scrim、failure、warning 和 destructive state 使用共享 semantic role。

## 状态模型

所有数据 surface 从下列状态中明确选择：

- loading；
- empty（真实空集合）；
- filter-empty；
- fresh/current；
- stale/Last-Known；
- partial；
- unavailable/unsupported；
- failure；
- review pending；
- outcome verified/unconfirmed/partial/unknown。

不得把 stale 写成 current、把 unsupported 写成 empty、把 cancellation 写成 rollback、把 exit 0 写成 verified。

## Domain-specific presentation

### Host/Security

- Host overview 和 detail 显示 fresh/stale/Last-Known/offline/never-refreshed。
- Vault、Known Host、passphrase、delete 和 backup/restore 使用共享 field/modal/review。
- Secret 在 View 内同步 copy-and-clear 后才跨 async boundary。

### Command/Terminal

- Composer → immutable review → structured stdout/stderr/status/duration。
- Terminal chrome 显示 Host/session/outcome；paste review 和 system handoff 明确风险。
- One-shot exec 与 PTY 的视觉相似不允许掩盖 lifecycle 差异。

### Remote Docker/Compose

- Containers、Images、Compose 使用 typed table、keyboard selection 和 inspector。
- 显示 Host、CLI/version/capability、sample time 和 Last-Known/failure。
- Destructive review 显示 dependency、volume/data loss 和 drift。

### Local Runtime

- Dashboard 与五类资源使用同构状态/inspector/review。
- System、History、Diagnostics 只展示 owner 提供的 typed/redacted data。
- Registry password/token 输入清空后不得出现在 outcome 或 history。

### Tools/Settings

- Snippet library/editor、Audit 和 Settings 使用 shared surfaces。
- 只展示真实可配置 owner；固定 refresh/Terminal contract 使用只读说明，不模拟不存在的 toggle。

## Accessibility 与 QA

最低验证矩阵：

- 760、960、1180、1440 宽度；
- System/Light/Dark；
- English/简体中文；
- 200% text；
- Reduced Motion；
- keyboard tab/selection/Escape/default action；
- VoiceOver label、identifier、hidden background 和 focus return；
- short-window sheet scrolling。

视觉 QA 必须基于生产 SwiftUI app。旧 React/Vite 原型和概念截图不再是 source of truth。
