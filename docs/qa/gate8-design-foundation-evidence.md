# Gate 8 Design Foundation 验证证据

状态：Verified / Archived
日期：2026-07-12

## 范围

本 child 建立 Gate 8 后续页面共用的原生 SwiftUI presentation foundation：

- Dark/Light semantic palettes、high-contrast resolution、spacing/radius/size/
  Dynamic Type typography tokens；
- `AppearanceMode.system/light/dark` 与
  `AppLanguage.system/english/simplifiedChinese`，以 app-target UserDefaults
  持久化，不修改 `MetadataDocument` schema 或 backup contract；
- English / 简体中文 String Catalog 与完整性测试；
- Capsule-visible Button、IconButton、Field、Select、Segmented、Toggle、Status、
  Panel、SectionHeader、DataTable、Inspector、Empty、Failure、Modal、ReviewToggle、
  Toast；
- Settings appearance/language proof surface 与 test-owned component gallery；
- 与 semantic palette 同源的 Terminal Light/Dark + ANSI theme payload，以及不替换
  request、WebView 或 SSH session 的 live theme update。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter DesignSystemTests` | PASS，9 tests，0 failure。 |
| `swift test --filter 'Terminal(EmulatorAdapter\|ResourceCatalog)Tests'` | PASS，theme/live bridge 与 resource policy 覆盖，0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 363 tests（36 controlled skip），CapsuleApp 63 tests（2 controlled skip），0 failure。 |
| `scripts/build.sh` | PASS，debug build。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `scripts/launch.sh --verify` | PASS，isolated `CAPSULE_DATA_DIR` launch。 |

Source policy 同时禁止 foundation 目录新增 `.borderedProminent`、`.roundedBorder`、
`Form` visible style、`ContentUnavailableView`、system switch toggle 与 `try?` 静默失败。
String Catalog 测试要求每个 key 同时具有非空 English 与 `zh-Hans` 值。

## 原生 UI 与 accessibility 证据

所有 launch 均使用 `/tmp/capsule-gate8-foundation/...` 下的隔离
`CAPSULE_DATA_DIR`，未连接真实 Host，也未执行真实 runtime mutation。

- Settings 在同一进程内从 Dark/English 切换到 Light/简体中文；AX tree 中选中态、
  按钮名称与窗口标题即时更新，无重启。
- component gallery 在 760 x 600 可达；短窗口证据为 macOS 实际最小外框
  760 x 508，主 ScrollView 可到达 Failure、Toast 与 Modal footer actions。
- `CAPSULE_DESIGN_SYSTEM_GALLERY_TEXT_SCALE=200` 使用
  `DynamicTypeSize.accessibility1` 验证 200% proof；首屏无横向溢出，后续组件可通过
  主 ScrollView 到达。
- icon-only controls 均要求 label、help 与 stable identifier；appearance/language
  segmented controls 暴露 selected trait。

截图与 AX 证据保存在当前 Trellis child 的 `research/` 目录。该目录随 task archive
保留，不作为 release bundle 内容。

## Design QA

源视觉真值：
`.trellis/tasks/07-12-gate8-design-foundation/research/prototype-settings-dark-en-1220x760.png`

最终原生实现：
`.trellis/tasks/07-12-gate8-design-foundation/research/native-settings-foundation-dark-en-1220x760-final.png`

两者以同一 1220 x 760、Dark/English、Settings 状态放入同一 comparison input。
首轮 P2 为原生 proof surface 文字密度偏大；修复后 typography 回到可缩放 semantic
text styles。最终没有 foundation 范围内仍可执行的 P0/P1/P2。参考原型的两列完整
Settings IA 与应用 shell 属于后续 Responsive Shell / Tools & Settings children，不在本
child 升格为已实现。

最新完整 design QA 报告：`design-qa.md`。

## 安全与兼容结论

- 无新增依赖、无 metadata/persistence schema change。
- 已有 `preferDarkAppearance` 保持可读，不做 silent rewrite；新 UI preferences 不进入
  metadata backup/restore。
- Terminal theme bridge 只调用 fixed function + encoded allowlisted payload；不发送 PTY
  input、不清 scrollback、不改变 session identity。
- theme failure 不使用 `try?` 忽略，仍进入现有 typed terminal failure/cleanup 路径。
- Terminal bundle checksum 与 offline/network/clipboard/log policy tests 保持通过。

## 最终 child 门

- `trellis-check` 已发现并修复 DesignSystem 越过 AppKit allowlist 的问题；AppKit 动态
  compatibility bridge 已收回既有 `CapsuleApp.swift` 边界，复跑 source policy 通过。
- `graphify update .` 已重建 8,540 nodes、23,630 edges、381 communities；随后用
  `graphify export html --node-limit 10000` 恢复已跟踪 HTML visualization。
- 最终 diff/secret review 已通过，Design Foundation child 已归档。本证据随
  Conventional Commit 固化；`Verified` 只适用于 Design Foundation，不表示 Gate 8
  parent 或后续页面已完成。
