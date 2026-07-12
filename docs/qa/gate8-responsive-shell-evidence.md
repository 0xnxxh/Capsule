# Gate 8 Responsive Shell 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围

本 child 将固定 `HSplitView` 改为 Precision Workbench 原生 SwiftUI 壳层：

- 216/68/58px adaptive Application Sidebar；
- 304/276/260px persistent Host Rail / Local Runtime subnav；
- 760–960px narrow overlay drawer，保留 Application Sidebar；
- Host Header 与 Overview / Docker / Commands / Terminal / Audit tabs；
- Local Runtime Dashboard / Containers / Images / Volumes / Networks /
  Registries / System / History / Diagnostics navigation；
- `Command-K` Host search、`Command-R` refresh、`Command-.` current-operation
  cancellation、Escape close、initial focus、focus return 与 background AX isolation；
- shell 新增静态文案的 English / 简体中文 String Catalog。

本范围只重组 presentation。Host selection、Remote Command、Terminal、Remote
Docker 与 Local Runtime 的 AppModel/Core owner、typed request、runtime truth、Audit、
timeout/cancel/cleanup 均保持原边界；未修改 `MetadataDocument` schema。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter WorkspaceLayoutTests` | PASS，5 tests，0 failure。 |
| `swift test --filter 'WorkspaceLayoutTests\|LocalRuntimeGate7PolicyTests\|AppModelTerminalTests\|AppModelRemoteDockerTests'` | PASS，受影响路径 0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 基线与 CapsuleApp 68 tests（2 controlled skip），0 failure。 |
| `scripts/build.sh` | PASS，debug build。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `scripts/launch.sh --verify` | PASS，isolated `CAPSULE_DATA_DIR` launch。 |

`WorkspaceLayoutTests` 固化 760/960/1180/1440 breakpoint、完整 Host tabs 与
Local Runtime section identity、main-window fixture 尺寸、drawer/focus/keyboard/AX
source contract。String Catalog 完整性测试继续要求每个 key 同时具有非空 English
与 `zh-Hans` 值。

## 原生 UI 与 accessibility 证据

所有 launch 使用 `/tmp/capsule-gate8-shell/...` 下的隔离 `CAPSULE_DATA_DIR`。
Host populated evidence 使用本地测试 metadata；没有连接真实 Host。Local Runtime
只执行既有 read-only discovery，没有执行 mutation。

- 760×600 Host drawer：Application Sidebar 保持可见；scrim 隔离背景；初始焦点在
  Close Hosts；`Command-K` 聚焦 search；Escape 关闭并返回 Hosts 入口。
- 760×600 Local Runtime drawer：初始焦点在 close；九个 section 具有稳定名称与
  identifier；选择后关闭 drawer 并保留 section state。
- 960×600：icon sidebar + overlay context navigation，无窗口级横向 overflow。
- 1180×760：216px labeled sidebar + 276px persistent rail；Host tabs 可选择且
  Commands tab 展示既有 composer。
- 1440×760：216px labeled sidebar + 304px persistent rail；完整文本与 detail 可达。
- 760×480 请求在 macOS 实际外框落到 760×508；drawer close/search/filter/scroll
  仍可达，无 persistent action overlap。

最终截图与 AX evidence 保存在 archived Trellis child 的 `research/` 目录，包括
`native-host-drawer-dark-en-760x600-final.jpg`、
`native-runtime-drawer-dark-en-760x600-final.jpg`、
`native-shell-dark-en-{960x600,1180x760,1440x760}-final.jpg` 与
`native-host-tabs-dark-en-1180x760-final.jpg`。

## Design QA

同尺寸 comparison input 使用：

- `docs/design/prototype/evidence/host-drawer-dark-en-760.png` ↔ final native
  Host drawer；
- `docs/design/prototype/evidence/runtime-drawer-dark-en-760.png` ↔ final native
  Local Runtime drawer。

修复项包括 drawer 覆盖 Application Sidebar、drawer close initial focus、Escape 后
focus return、fixture window 尺寸受 SwiftUI restoration 覆盖，以及缺失 Host tabs。
最终没有 Responsive Shell 范围内未解决的 P0/P1/P2。资源页内部 table/inspector
visual redesign 属于后续 Remote Docker/Compose 与 Local Runtime children。

## 安全与兼容结论

- 无新增依赖、无持久化 schema change、无 AppKit/WebKit 边界扩大。
- `Command-.` 仅路由到现有 typed cancel owners，不创建 fallback 或隐藏结果。
- Local Runtime section 拆分只改变 presentation composition，不乐观修改 inventory。
- Host tab 选择为 view-local presentation state；切换 Host 回到 Overview，不重建或
  变更任何 immutable execution request。
- task quality check、diff check、secret scan 与 packaged isolated launch 均通过。
