# 验证与发布证据

状态：Draft  
最后更新：2026-07-08

## 原则

- 能自动测就自动测。
- 远程操作必须有失败路径验证。
- 安全相关功能必须验证拒绝路径，不只验证成功路径。
- 发布证据必须能回指需求、实现、测试和已知风险。

## MVP-0 验收矩阵

| 范围 | 验收 | 证据位置 |
|---|---|---|
| Host CRUD | 可新增、编辑、删除 Host；字段校验明确；重复 Host 行为明确。 | 待代码实现后补测试链接。 |
| Credential Reference | Secret 不写入业务数据库；删除行为符合策略。 | 待代码实现后补测试链接。 |
| SSH connection | 至少一条 auth 路径可稳定连接；失败阶段可区分。 | 待 SSH spike。 |
| Known Host Verification | first-use、accept、reject、changed-key 都可验证。 | 待 SSH spike 和 UI 测试。 |
| Remote Probe | 只执行 allowlisted read-only commands；timeout 和 parse failure 显示 unknown。 | 待 probe fixtures。 |
| Host Snapshot | 成功保存最后一次状态；离线可展示 Last-Known View。 | 待 persistence 测试。 |
| Audit Record | MVP-0 record types 全部可写入和查看。 | 待 integration/UI 测试。 |
| Privacy | 默认不上传 hostname、IP、username、command output、remote path。 | 待安全测试和代码审计。 |
| Performance | 20 Host 下列表可扫描；打开 app 到识别异常小于 10 秒。 | 待性能测试。 |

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
