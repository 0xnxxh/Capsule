# ADR 0001: Encrypted Credential Vault

日期：2026-07-10
状态：Accepted

## 背景

Hostlight MVP-0 必须支持 password、private key 和 passphrase-protected private key SSH authentication。产品明确禁止使用 Apple Keychain，同时要求 secret 不进入 Host metadata、日志、Audit Record 或默认同步路径。

## 决策

- Hostlight 使用应用自有的本地 Encrypted Credential Vault。
- 用户通过独立 master password 解锁 Vault。
- Master password、等价解锁 token 和可直接复用的派生密钥不持久化；app 重启后必须重新解锁。
- Credential Reference 只保存 Vault entry id、类型和非秘密展示信息。
- Vault 可以保存 password、private key 和用户明确选择保存的 private-key passphrase。
- 密码学实现必须使用成熟、受维护的库，提供 memory-hard password KDF、随机 salt、authenticated encryption、随机 nonce 和版本化参数。
- 禁止自研密码学原语，禁止 silent fallback，禁止将 secret 写入临时明文文件。
- 使用 Swift-Sodium 0.11.0 随包提供的 libsodium。
- KDF 为 Argon2id 1.3，默认使用 libsodium `OpsLimitModerate` / `MemLimitModerate`；Vault 保存实际参数和 16-byte 随机 salt。
- AEAD 为 XChaCha20-Poly1305-IETF；每次写入由 libsodium 生成新 nonce，nonce 随密文保存。
- Envelope `formatVersion = 1`，算法标识为 `argon2id13+xchacha20poly1305ietf`，KDF 参数、salt 和格式元数据作为 additional authenticated data。
- Vault 文件与 metadata 文件均为 `0600`，使用同目录临时文件、flush/fsync 和原子 rename；失败后不替换内存状态。
- 当前仅支持 format version 1；未知版本或校验/解码失败显式返回 Vault damaged，不做 silent migration 或 fallback。

## 影响

- 首次使用需要创建 master password，之后每次 app 启动需要解锁。
- Hostlight 不提供 master password 恢复后门，UI 必须明确凭据不可恢复风险。
- Vault 文件权限、原子写入、损坏检测、备份、恢复和重加密都属于发布门禁。
- `ssh-agent` 可后续评估，但不属于 MVP-0 必需认证路径。
- Swift `Data` 和第三方密码学对象可能产生运行时复制；实现对自有可变缓冲区做 best-effort zeroization，但不宣称可证明的全进程内存擦除。

## 备选方案

- Apple Keychain：不采用，违反产品约束。
- 完全不持久化：不采用，无法满足已选择的应用加密 Vault 产品体验。
- 仅依赖外部 secret manager 或 ssh-agent：不采用，不能保证三种必需认证路径独立可用。

## 验证

- 业务存储和日志扫描不包含 password、private key、passphrase 或 master password。
- 错误 master password 不能解密 Vault，且不会修改原文件。
- Vault 重启后保持 locked，正确 master password 可恢复全部 Credential Reference。
- Password、private key、private key + passphrase 三种 SSH authentication 均有真实集成测试证据。
- 自动化证据见 `Tests/HostlightCoreTests/CredentialVaultTests.swift`、`scripts/test-integration.sh` 和 `docs/qa/release-evidence-mvp0.md`。
