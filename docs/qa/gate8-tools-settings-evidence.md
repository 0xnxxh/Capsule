# Gate 8 Tools & Settings 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围与能力边界

本 child 将 Command Snippets library/editor、Global/Host Audit 与 General、Security、
Local Data、Terminal Settings 迁移到 Precision Workbench shared surfaces。AppModel 与
CapsuleCore 继续拥有 typed Snippet persistence/rendering、redacted Audit、appearance/
language preference、probe settings、Vault、Known Host、metadata backup/restore 与
terminal safety 合同；View 只持有编辑草稿、筛选和复核状态。

原型中的 preference 只有存在真实生产 owner 时才实现为控件：Appearance、Language、
probe timeout、Vault manage/lock、metadata export/restore 与 Audit clear 可执行；background
refresh、Known Host fail-closed、Terminal theme、固定 5,000-row scrollback、paste review/
64 KiB limit 和 transcript non-persistence 明确展示为固定合同。未新增 lock-on-sleep、Audit
retention、可编辑 terminal font/scrollback/paste toggle 或 persisted snippet timeout。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter ToolsSettingsPresentationTests` | PASS，7 tests，0 failure。 |
| `swift test --filter 'ToolsSettingsPresentationTests\|DesignSystemTests\|HostsSecurityPresentationTests\|CommandSnippetRendererTests\|CommandSnippetPersistenceTests\|BackupRestoreTests\|VaultBackupRestoreTests\|MetadataStoreTests'` | PASS，Core 35 + App 20 tests，0 failure。 |
| `scripts/test.sh` | PASS；完整 Core/App unit matrix，0 failure。 |
| `scripts/build.sh --clean` | PASS。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `CAPSULE_DATA_DIR=<isolated> scripts/launch.sh --verify` | PASS。 |

聚焦测试固定以下合同：

- 899px 使用 overlay inspector，900px 使用 split inspector；Settings section identity、
  symbol 与 navigation key 稳定；
- Snippet 搜索、risk 与 allowed environment 筛选始终作用于 typed `CommandSnippet`；
- Audit 搜索、outcome、kind 与 Host scope 始终作用于 redacted `AuditRecord`；
- owned copy 全部解析为 English/简体中文，且禁止 `Form`、system alert、confirmation
  dialog、bordered prominent 等默认 visible fallback；
- controlled Tools fixture 只投影 3 个 typed Snippets、5 个 redacted Audit records、2 个
  Credential References 与 1 个 Known Host，不写 metadata/Vault、不启动 transport 或
  runtime mutation。

## Packaged UI 与 Design QA

视觉 fixture 只在 `CAPSULE_TOOLS_UI_FIXTURE=1` 时启用，支持 settings/security/
local-data/terminal/snippets/audit state、Dark/Light 与 English/简体中文。退出后所有
`launchctl` 环境变量、临时 `CAPSULE_DATA_DIR`、app process、reference browser tab 与本地
HTTP server 均已清理。

- 1280×720 Dark/English Settings 与原型同状态同图比较：Application Sidebar、section
  rail、header/save action、cards 与信息密度一致；native 额外呈现真实 probe 和 refresh
  cleanup 合同，没有复制原型的假 refresh toggle。
- 1280×720 Dark/English Snippets/Audit 与原型同状态同图比较：header/search/filter、typed
  table、risk/outcome status 与 row density 一致；native 保留完整 typed environment 与
  Audit event identity。
- Snippet editor 已通过原生 Computer Use 打开：definition、risk、execution-time timeout、
  allowed environments、typed variables、Cancel/Save 均可达，secret 说明可见。
- 760×600 Light/简体中文 Terminal Settings：compact horizontal section navigation、两张
 固定合同卡、5,000 rows、64 KiB、paste review 与 non-persistence 无裁切或重叠。

视觉检查修复了 section button 装饰 SF Symbol 被 VoiceOver 合并后造成的重复 selected
朗读；图标现在 `accessibilityHidden(true)`，按钮仍有完整本地化名称和 selected trait。
没有未解决的 Tools & Settings P0/P1/P2。

## 安全、数据与兼容结论

- 未修改 `MetadataDocument` schema、Snippet/Core parser、Audit projection、Vault 或 backup
  格式；未新增依赖、AppKit/WebKit 边界或 silent fallback。
- Snippet editor 不持有执行 secret；secret variable 无默认值，执行 timeout 不伪装成
  persisted definition 字段。
- Host Audit 不提供全局 destructive clear；Global Audit clear 使用显式 shared review，
  metadata/Vault restore 继续 staged validation、atomic replacement 与 old-state preservation。
- 固定 Terminal/refresh/security 合同不可在 Settings 中关闭；错误继续通过 typed owner
  显式暴露，不产生 mock success。
