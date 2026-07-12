# Gate 8 Hosts & Security 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围

本 child 将以下原生 SwiftUI 界面迁移到 Precision Workbench：

- Host Rail row、Host Header、Overview metrics、Connection 与 Recent Activity；
- Host Editor metadata/credential fields；
- Vault missing/locked/unlocked、change password、encrypted backup/restore；
- Known Host first-use/changed-key review、one-time passphrase；
- Host deletion与 metadata restore review；
- owned error presentation 与 English/简体中文 String Catalog。

Host freshness 仍由 `SnapshotFreshness` / `HostHealth` 投影；View 不建立第二套
truth。Vault、Known Host、metadata、Audit、SSH 与 backup service owner 未变化；未修改
`MetadataDocument` schema、未新增依赖、未扩大 AppKit/WebKit 边界。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter 'HostsSecurityPresentationTests\|DesignSystemTests\|WorkspaceLayoutTests\|OneTimeSecretInputTests'` | PASS，20 tests，0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 与 CapsuleApp 全量 unit 0 failure（controlled skips 保持既有）。 |
| `scripts/build.sh` | PASS，debug build。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `scripts/launch.sh --verify` | PASS，isolated `CAPSULE_DATA_DIR` launch。 |

`HostsSecurityPresentationTests` 固化：

- never-refreshed、warning、healthy、stale、Last-Known、unavailable 状态投影；
- owned Host/security flows 的 stable identifiers 与禁止 `Form`、system alert、
  confirmation dialog、`ContentUnavailableView` 等 visible fallback；
- restore review、interactive-dismiss boundary 与 one-time secret pre-clear handoff；
- English/简体中文 state copy。

Core 已有 `CredentialVaultTests`、`VaultBackupRestoreTests`、`BackupRestoreTests`、
`MetadataStoreTests`、SSH/refresh/terminal/remote-Docker tests 继续验证 staged validation、
copy-on-write/atomic replacement、failure preservation、Known Host blocking、Audit、
timeout/cancel/cleanup 与 owner-only file permissions。

## 原生 UI 与 accessibility 证据

所有 launch 使用 `/tmp/capsule-gate8-hosts-security/` 下的隔离数据目录。没有连接真实
Host，也没有执行真实 remote/runtime mutation。受控测试 Vault 与 Host 使用人工测试
secret，仅存在于隔离目录，未进入源码、diff、Audit 或截图可读文本。

- 1180×760 Dark/English：Vault missing surface 可滚动到固定 footer；密码不一致显示
  inline validation；创建后 secret fields 在 async task 前同步清空，Vault 进入 unlocked。
- 1180×760 Dark/English：Add Host editor 的 metadata 与 credential fields、Cancel/Add
  footer 在 480px modal body 内可达；创建隔离 Host 后显示 never-refreshed，而非 healthy。
- Host search 使用不存在文本时显示 `No matching Hosts`，与零 Host empty 分离。
- 1440×760 Dark/English：stale metrics 全部标记 Historical；offline Host 展示
  `[tcp/connection-refused]` typed evidence、recovery 与 retry，不冒充 empty/success。
- 760×480 请求在 macOS 外框显示为 760×508；Host Header、tabs、stale banner、metrics
  与主 ScrollView 可达，无 persistent action overlap 或窗口级横向 overflow。
- 960×600 Light/简体中文：empty workspace、Host drawer、Vault status 与 navigation 文案
  即时本地化；drawer focus 落在 close，背景由 shell accessibility isolation 保护。
- modal/restore/error overlay 使用 scrim、initial action focus、Escape cancel 与 background
  `accessibilityHidden`；Known Host 与 passphrase 阻止无语义 dismiss。

截图与 AX evidence 保存在 archived child 的 `research/` 目录，包括：

- `native-host-overview-dark-en-1440x900-final2.png`；
- `native-host-offline-dark-en-1440x760.png`；
- `native-host-overview-dark-en-760x480-final.png`；
- `native-host-empty-light-zh-960x600-final.png`；
- `source-vs-native-host-overview-final.png`。

## Design QA

comparison input 将 `docs/design/prototype/evidence/overview-dark-en-1440.png` 与
最终原生 Host Overview 放在同一 side-by-side 中审查。首轮差异是 native Overview
缺少明确 fresh strip、Known Host 与 Recent Activity，且 metrics 缺少 panel hierarchy；
实现随后补齐 fresh truth strip、typed stale/offline regions、metric panels、Known Host
metadata 与可进入 Host Audit 的 Recent Activity。

最终原生 stale fixture 故意不同于 prototype fresh state：它保留相同信息层级，但以
warning strip 与 Historical labels 显式证明 runtime truth 语义。最终没有 Hosts &
Security 范围内未解决的 P0/P1/P2。

## 安全与兼容结论

- secret 仍是 view-local；Vault/master password/private-key passphrase 通过
  `OneTimeSecretInput.take` 在建立 async task 前同步 copy + clear。
- Known Host changed-key 仍默认阻止连接，accept/reject 使用原 AppModel/Core flow；
  原始 fingerprint 与 typed failure 保持可观察。
- metadata/Vault restore 仍由现有 staged validation 与 atomic replacement 实现；
  自定义 review 只改变 presentation，不绕过 validation 或 Audit。
- Host deletion 继续等待 refresh/Terminal/Command/Docker cleanup，并保留 credential
  rollback；自定义 review 不乐观修改 UI truth。
- 无 silent fallback、mock success、schema migration、真实远端 mutation或新增依赖。
