# 验证与发布证据

状态：MVP-0 Verified
最后更新：2026-07-10

## 原则

- 能自动测就自动测。
- 远程操作必须有失败路径验证。
- 安全相关功能必须验证拒绝路径，不只验证成功路径。
- 发布证据必须能回指需求、实现、测试和已知风险。

## MVP-0 验收矩阵

| 范围 | 验收 | 证据位置 |
|---|---|---|
| Host CRUD | 可新增、编辑、删除 Host；字段校验明确；重复 Host 行为明确。 | `MetadataStoreTests`；最终 UI Add Host 表单；组合 metadata transaction 测试。 |
| Encrypted Credential Vault | 不使用 Apple Keychain；master password 不持久化；app 重启后 locked；错误密码不修改原 Vault；Change Master Password 可安全重加密；secret 不进入业务数据库或日志。 | `CredentialVaultTests` 6/6；最终 UI Vault create/restart-lock；`scripts/secret-scan.sh`。 |
| Credential Reference | 仅保存 Vault entry id 与非秘密 metadata；删除和共享引用行为符合策略。 | `MetadataStoreTests.testHostAndCredentialReferenceMutationsAreAtomic`；runtime canary scan。 |
| SSH connection | Password、未加密 private key、passphrase-protected private key 三条路径均可真实连接；失败阶段可区分。 | `scripts/test-integration.sh`，三条 `PASS product-*-authentication`。 |
| Known Host Verification | first-use、accept、reject、changed-key 都可验证。 | Product integration first-use/changed-key tests；最终 `.app` 首次指纹确认 UI。 |
| Remote Probe | 只执行 allowlisted read-only commands；timeout 和 parse failure 显示 unknown。 | `LinuxProbeTests` 4/4；黑洞 timeout/cancellation；最终 `.app` 真实 probe。 |
| Host Snapshot | 成功保存最后一次状态；离线可展示 Last-Known View。 | Product integration snapshot preservation；最终 `.app` 断开 Docker host 后保留 CPU/memory/disk/uptime。 |
| Audit Record | MVP-0 record types 全部可写入和查看。 | Metadata audit assertions；最终 UI 显示 Vault/Host/Credential/connection/trust/probe/failure/Last-Known 事件。 |
| Privacy | 默认不上传 hostname、IP、username、command output、remote path。 | 无网络同步实现；static probe raw output parsing 后释放；source/runtime/diff scan 通过。 |
| Performance | 20 Host 下列表可扫描；打开 app 到识别异常小于 10 秒。 | MVP-0 未做 20 Host 基准，保留为 Gate 1 限制；单 Host 冷启动验证 3 秒存活。 |

完整命令、版本、结果与限制见 `docs/qa/release-evidence-mvp0.md`。

## 后续功能验收占位

Docker Management：

- Docker permission denied。
- List containers。
- Logs。
- Inspect。
- Start/stop/restart。
- Post-action refresh。
- Audit Record。

SFTP：

- Browse local/remote。
- Upload/download。
- Cancel/retry。
- Conflict modal。
- Permission denied。
- Disk full。
- Resume after pause。
- Resume after reconnect。

Command Snippets：

- Variable validation。
- Risk levels。
- Environment restrictions。
- Confirmation。
- Timeout。
- Cancellation。
- stdout/stderr retention。
- Rerun。
- Audit Record。

Terminal：

- External handoff。
- Embedded rendering。
- Copy/paste。
- Paste safety。
- Tabs/splits。
- Keepalive/reconnect。

## Credential Vault 验收明细

- Create Vault。
- Correct master password unlock。
- Wrong master password rejection without mutation。
- App restart returns to locked state。
- Lock Now 清除当前解锁会话中的 secret material。
- 解密后的 secret 不跨无关认证操作缓存，Lock Now 后旧引用不可继续发起认证。
- Change Master Password 成功重加密。
- Change Master Password 中断或失败时原 Vault 仍可解锁。
- Vault authentication failure / corruption detection。
- Missing Credential Reference。
- Password credential add/update/delete。
- Private key credential add/update/delete。
- Passphrase 默认不保存；用户显式选择后才保存。
- Host metadata、Audit Record、debug log、crash log 和 fixture secret scan。

## SSH Authentication 验收明细

- Password authentication against a controlled SSH test host。
- Unencrypted private key authentication against a controlled SSH test host。
- Passphrase-protected private key authentication against a controlled SSH test host。
- 三种路径分别验证 timeout、cancellation、authentication failure 和 Known Host Verification。
- `ssh-agent` 不得作为三种必需路径缺失时的 fallback。

## 发布证据模板

每个 release candidate 需要记录：

```md
# Release Evidence

版本：
日期：
范围：

## 需求范围
- ...

## 自动测试
- ...

## 手动验收
- ...

## 安全检查
- ...

## 性能检查
- ...

## 已知问题
- ...

## 发布结论
- Go / No-go：
- 负责人：
```
