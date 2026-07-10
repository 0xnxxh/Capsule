# Capsule MVP-0 and Identity Migration Release Evidence

版本：MVP-0 Safe Host Visibility + Capsule identity migration
日期：2026-07-10
结论：Go

## 环境

- macOS 27.0 build 26A5378j，Apple Silicon。
- Xcode 27.0 beta build 27A5209h，Swift 6.4。
- 所有 Swift/Xcode 命令通过 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`；未修改全局 `xcode-select`。
- Apple `container` CLI 1.1.0；integration script 按原始状态启动/停止 system service。
- 关键锁定版本：Citadel 0.12.1、swift-nio-ssh 0.3.6、Swift-Sodium 0.11.0。

## 完成范围

- 纯 SwiftUI 暗色优先三栏工作台，无 AppKit、bridge 或 private API。
- Host CRUD、Credential Reference、Known Host Verification、只读 Linux Probe、Host Snapshot、Last-Known View、Audit Log、Settings。
- Encrypted Credential Vault：Argon2id 1.3 + XChaCha20-Poly1305-IETF、master password 不持久化、重启 locked、Change Master Password、`0600` 原子写。
- Password、OpenSSH Ed25519 private key、passphrase-protected OpenSSH Ed25519 private key 三条独立真实认证路径。
- Package、targets、modules、files、bundle、executable、environment variables、Application Support 和 Vault domain 已迁移为 Capsule。
- Apple `container` UI/版本管理、远端 Docker/Compose、SFTP、Command Snippets、Interactive SSH Terminal 未实现且无 UI 入口。
- 旧产品数据、环境变量和 Vault 不自动读取或迁移。

## 自动验证

| 命令 | 结果 |
|---|---|
| `scripts/build.sh --clean` | PASS；Capsule targets final clean debug build 117.17 秒。 |
| `scripts/test.sh` | PASS；18 tests，3 个受控集成测试在无 fixture 时显式 skip，0 failures。 |
| `scripts/test-integration.sh` | PASS；Apple `container` CLI 驱动 3 个受控 OpenSSH product tests，0 failures；service 前后均为 stopped。 |
| `scripts/secret-scan.sh` | PASS；AppKit/private API、Keychain、ssh-agent、future-gate source、private-key marker、git diff token pattern 均未命中。 |
| `scripts/package-app.sh` | PASS；final release build 142.23 秒，生成并 ad-hoc sign `build/Capsule.app`。 |
| `scripts/launch.sh --verify` | PASS；隔离数据目录启动后进程存活。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `swift package describe` | PASS；package=`Capsule`，targets=`CapsuleCore`、`CapsuleApp`、`CapsuleCoreTests`。 |
| identity residue scan | PASS；排除 `.git` 和生成 `.build` cache 后，源码、配置、正式文档和文件名无旧产品标识。 |

测试覆盖包括：Host validation/duplicate/CRUD cascade、metadata atomicity/permissions/write failure、Vault lifecycle/wrong password/change password/failure preservation/damage/restore/permissions、probe complete/partial/invalid/allowlist、SSH auth/trust/changed-key/auth failure/timeout/cancellation/Last-Known preservation。

## 真实 SSH 集成

`scripts/test-integration.sh` 每次在 `mktemp` 生成随机 password、passphrase 和两把 Ed25519 key，通过 Apple `container build` 和 `container run` 启动本地 Alpine/OpenSSH container，仅绑定 `127.0.0.1`。Container/image 名称包含当前 process id，测试输入目录只读挂载，测试结束 trap 只删除本次 container、image、fixture，并仅在脚本自行启动 service 时停止 service。

- PASS password authentication。
- PASS unencrypted Ed25519 private-key authentication。
- PASS passphrase-protected Ed25519 private-key authentication。
- PASS first-use trust block/capture/accept。
- PASS changed host key block。
- PASS read-only snapshot probe。
- PASS authentication failure classification。
- PASS one-second blackhole handshake timeout；最终用例总耗时 1.265 秒，门槛 <3 秒。
- PASS active cancellation；与 timeout 同一用例验证，门槛 <3 秒。
- PASS prior snapshot preservation after host-key rotation。
- PASS generated password/passphrase/private-key marker absent from metadata/audit runtime state。
- PASS Apple `container` service lifecycle restored to the pre-test stopped state。

## UI QA

通过最终 release `.app` 与隔离 `CAPSULE_DATA_DIR` 验证：

- 首启三栏空状态；Sidebar 仅 All Hosts、Unhealthy、Vault、Audit Log、Settings。
- Vault create 文案明确“不使用 Apple Keychain”和 master password 不可恢复。
- 重启后 Vault locked；正确密码可解锁。
- Add Host 表单包含完整 Host 字段与 Password / Private Key / Private Key + Passphrase；Save passphrase 默认关闭。
- 真实 Password Host 触发首次 SHA-256/ssh-ed25519 Known Host sheet，接受后 probe 成功并显示 latency/CPU/memory/root disk/uptime/sample time。
- 停止受控 SSH container 后 refresh 显示 TCP 错误，Last-Known View 保留前次指标和时间。
- Audit Log 显示 Vault、Host、Credential、connection、knownHostAccepted、probe success/failure 和 Last-Known 访问类型；无 secret 值。
- Settings 显示 Encrypted Credential Vault provider/state/location、Lock/Change Password 管理、只读 probe timeout、local data 和 dark appearance。
- Accessibility tree 为关键按钮、字段、状态、表格和 sheet 提供可读 label；最终截图确认暗色、高密度、三栏层级。

## 安全证据

- Vault envelope 与 payload 设计：`docs/adr/0001-encrypted-credential-vault.md`。
- Vault、metadata 权限均由测试确认 `0600`；父目录 `0700`。
- 认证 secret 只从 Vault 解密到内存；不创建明文 key/password 临时文件，不记录 raw SSH/probe output。
- 最终 UI 随机 password 对隔离 metadata/Vault/audit 目录做精确 canary 扫描，无命中；测试 fixture 随后删除。
- Master password 与可复用派生 key 不持久化；进程重启重新 locked。
- 无 silent credential fallback、Keychain fallback、ssh-agent fallback 或 mock success。

## 已知限制

- MVP-0 私钥导入仅保证 OpenSSH Ed25519；其他算法显式失败。
- 支持 Linux `/proc` 与 `df -P /` 的静态 probe；非 Linux Host 不在本版本范围。
- Swift `Data`/第三方对象可能复制 secret；自有缓冲区仅能 best-effort zeroize，不能证明全进程内存擦除。
- 依赖构建会显示 Swift-Sodium 的通用 Homebrew 提示和 BigInt 的 watchOS deployment warning；产品 target 无编译告警，实际使用锁定依赖及 Swift-Sodium 随包 XCFramework。
- 未执行 20 Host 性能基准；这是 Gate 1 的明确后续项，不影响单 Host MVP-0 功能正确性。
- Release bundle 为本地 ad-hoc signed，未做 Developer ID notarization 或分发。
- 项目身份切换不兼容旧本地 metadata/Vault；旧数据保留原地但 Capsule 不读取。

## Go / No-Go

Go。MVP-0 所有用户指定的 build、test、launch、三种 SSH 认证、Vault、Known Host、Probe、Last-Known、Audit、UI QA 与 secret scan 门槛均已通过；未通过降级、mock、删除测试或隐藏失败完成验收。
