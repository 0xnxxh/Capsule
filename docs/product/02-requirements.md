# 需求规格

状态：Draft  
最后更新：2026-07-08

## 用户故事

### 使用 SSH 凭据连接

作为用户，我可以为 Host 选择 password、private key 或 private key + passphrase 认证，并将凭据保存在 Hostlight 本地加密 Vault 中，不依赖 Apple Keychain。

验收标准：

- 三种认证路径都属于 MVP-0 必需能力，不能以其中一条成功代替其余路径。
- Vault 由用户 master password 解锁，master password 不得持久化。
- Private key 和 passphrase 不得写入 Host metadata、日志或 Audit Record。
- Passphrase 只有在用户明确选择保存时才进入 Vault；否则仅在当前解锁会话内使用。
- Vault 锁定、master password 错误、Credential Reference 缺失必须显示明确原因，不能 silent fallback。

### 查看服务器概况

作为用户，我打开 Hostlight 后，可以在 Host List 中看到所有服务器的在线状态、延迟、CPU、内存、磁盘、Docker 异常、传输任务和最后刷新时间，快速判断是否需要处理。

验收标准：

- 每台 Host 有清晰 Health Indicator。
- 异常 Host 可优先排序或置顶。
- 指标超过阈值时显示颜色和简短原因，不能只显示红点。
- 不可用指标显示 unknown 和原因，不能伪装为正常。

### 查看详情和处理 Docker

作为用户，我点进一台 Host 后，可以看到状态详情和 Docker 容器列表，并对容器执行 restart、logs、inspect 等非破坏性动作。

验收标准：

- 无 Docker 权限时显示原因和修复建议。
- 执行动作前显示目标容器名和命令预览。
- 执行结果保存为 Audit Record。
- Destructive Docker Action 不进入 MVP。

### 快速传文件

作为用户，我可以把本地文件拖到远端目录，看到进度并在失败后重试，不必打开单独的 SFTP app。

验收标准：

- 支持上传、下载、取消、暂停、继续。
- 覆盖冲突必须确认。
- 失败显示 SSH/SFTP 错误原因和可操作建议。
- 1GB 文件恢复能力必须先通过 library spike 验证，不能默认承诺。

### 执行快捷命令

作为用户，我可以对单台 Host 执行预设命令，如 `docker compose ps`、`systemctl status nginx`、`tail -n 200 app.log`，并看到结构化输出。

验收标准：

- Command Snippet 支持变量。
- 高风险命令二次确认。
- 输出包含开始时间、结束时间、duration、exit code、stdout、stderr。
- 输出按 Command Block 展示，可复制、重跑、保存为 snippet。

## 概念数据模型

| 对象 | 字段 |
|---|---|
| Host | id, name, hostname, port, username, authRef, tags, environment, groupId, defaultRemotePath, createdAt, updatedAt |
| CredentialRef | id, kind, vaultEntryId, displayName, lastUsedAt |
| CredentialVault | id, formatVersion, kdfParameters, encryptedPayload, createdAt, updatedAt |
| HostSnapshot | hostId, sampledAt, latencyMs, cpu, memory, disk, network, dockerSummary, errors |
| DockerContainer | hostId, id, name, image, status, health, ports, cpu, memory, restartCount |
| TransferJob | id, hostId, direction, localPath, remotePath, size, transferred, status, error, createdAt |
| CommandSnippet | id, name, command, variables, riskLevel, allowedEnvironments, timeoutSec |
| CommandRun | id, hostId, snippetId, commandRendered, startedAt, endedAt, exitCode, stdoutRef, stderrRef |
| AuditRecord | id, kind, hostId, actor, startedAt, endedAt, outcome, summary, redactedDetailsRef |

说明：

- `jumpHostId` 属于 P1，不进入 MVP-0 UI、验证、导入和测试。
- 字段列表是概念模型，不是数据库 schema。
- 持久化、加密、迁移和删除规则由 `docs/engineering/00-architecture.md` 与安全文档继续细化。

## 信息架构

```mermaid
flowchart TD
  A["Sidebar: Workspaces / Groups / Tags"] --> B["Host List"]
  B --> C["Host Detail"]
  C --> D["Overview / Status"]
  C --> E["Docker"]
  C --> F["Files / SFTP"]
  C --> G["Commands"]
  C --> H["Terminal"]
  C --> I["Audit"]
  J["Command Palette"] --> B
  J --> F
  J --> G
```

## 错误分类

MVP-0 至少需要区分：

- DNS failure。
- TCP connection failure。
- SSH handshake failure。
- Authentication failure。
- Known host first use。
- Known host changed。
- Remote Probe timeout。
- Remote Probe parse failure。
- Permission denied。
- Offline Last-Known View。

后续功能继续扩展：

- Docker permission failure。
- Docker command timeout。
- SFTP path conflict。
- SFTP permission denied。
- Local file access denied。
- Command Snippet validation failure。
