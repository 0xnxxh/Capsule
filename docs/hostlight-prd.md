# Hostlight PRD

日期：2026-07-08  
状态：Draft v0.1  
产品名：Hostlight（暂定，正式发布前需商标/域名/App Store 检索）

## 1. 背景

开发者和轻量运维用户每天要在多台服务器之间切换：登录 SSH、看状态、查 Docker、传文件、执行固定命令。现有工具大多分裂为三类：

- 终端型：iTerm2、Warp、Tabby、Prompt，终端强，但服务器状态和 Docker 管理弱。
- SSH 管理型：Termius、Core Shell、Royal TSX、SecureCRT，连接管理强，但 Docker/status 对 macOS 桌面用户不够直观。
- 服务器监控型：ServerCat，状态和 Docker 强，但更偏移动端体验，SFTP 和桌面级工作流不足。

Hostlight 的机会是用 SSH 作为唯一信任通道，把“连接后常做的事”变成桌面工作台。

## 2. 产品定位

Hostlight 是 macOS 原生 SSH 服务器工作台。

它让用户在列表里直接看服务器健康，在详情页查看状态、管理 Docker、快速传文件，并安全执行预设命令，无需每次进入交互式 SSH。

## 3. 目标用户

| 用户 | 场景 | 关键诉求 |
|---|---|---|
| 独立开发者 | 管理 2-20 台 VPS、数据库、side project 服务 | 少配置、快速看问题、传文件、重启服务 |
| Homelab 用户 | NAS、Docker、媒体服务、内网机器 | Docker 状态、磁盘/网络、批量命令、SFTP |
| 小团队工程师 | dev/staging/prod 服务器 | 环境标签、命令模板、凭据安全、审计 |
| 轻量运维/SRE | 临时排障、看日志、处理容器 | 多主机概览、低风险远程动作、输出记录 |

## 4. 成功指标

MVP 上线 8 周：

- 激活：60% 新用户在首日添加至少 2 台 host。
- 留存：D7 留存 > 28%，W4 留存 > 18%。
- 价值行为：每周至少一次使用 status、Docker、SFTP、quick command 中任意两类功能的用户占活跃用户 > 35%。
- 效率：从打开 app 到发现异常服务器 < 10 秒。
- 安全：远程命令执行、Docker destructive action、文件覆盖均有明确确认和审计记录。

## 5. MVP 范围

### P0

1. Host 管理
   - 新增/编辑 host：名称、地址、端口、用户名、认证方式、标签、环境、默认路径。
   - 支持 SSH key、password、passphrase、ssh-agent（非 App Store 版本优先）。
   - known_hosts 指纹确认与变更警告。
   - 从 `~/.ssh/config` 导入 host（非 App Store 版本 P0；App Store 版本 P1/受限）。

2. 列表概览
   - 三栏 macOS 布局：sidebar 分组、host list、detail。
   - host row 显示：在线状态、延迟、CPU、内存、磁盘、Docker 异常数、文件传输状态、最后刷新时间。
   - 支持搜索、标签过滤、环境过滤、异常优先排序。

3. 状态详情
   - 系统信息：OS、kernel、uptime、load average、CPU per-core、memory、swap、disk、network、top processes。
   - 采样方式：SSH 执行只读命令，Linux 优先读取 `/proc`；非 Linux 降级为基本 ping/ssh/uptime。
   - 刷新：手动刷新、按 host 配置间隔、后台低频刷新。

4. Docker 管理
   - 检测 Docker 可用性和权限。
   - 容器列表：name、image、status、health、ports、cpu、memory、restart count。
   - 容器动作：start、stop、restart、pause/unpause、logs、inspect。
   - destructive action（remove、prune）不进 MVP。
   - 所有动作显示将执行的命令预览和结果 block。

5. SFTP 快速传文件
   - 参考 Termius 的 SFTP 工作流：在同一 host 上浏览、传输和管理 local / remote 文件。
   - 单 host 双栏文件浏览：local / remote。
   - 拖拽上传/下载。
   - 传输队列：进度、速度、剩余时间、暂停/继续、取消、失败重试。
   - 冲突处理：跳过、覆盖、重命名、按时间覆盖。
   - 最近路径、收藏路径、打开本地 Finder、复制远端路径。

6. 快捷命令
   - Command Snippets：名称、命令、变量、适用环境、风险级别。
   - 对单 host 执行；批量执行放 P1。
   - 输出按 Warp 式 command block 呈现：命令、开始/结束时间、exit code、stdout/stderr、复制、重跑。
   - 高风险命令需二次确认。

7. 基础终端
   - 从详情页打开 terminal tab。
   - 支持多 tab、split view、复制/粘贴、字体主题、保持连接。
   - 可选外部打开 iTerm2/Terminal。

8. 安全与本地存储
   - 凭据默认存 macOS Keychain。
   - Host 配置本地加密存储。
   - 不上传服务器地址、用户名、命令输出，除非用户显式开启同步。
   - 审计日志本地保存：连接、命令、Docker 动作、文件传输。

### P1

- 批量快捷命令，多 host 并发执行。
- Jump host / ProxyJump / bastion。
- Port forwarding 管理。
- Docker compose project 识别与 compose logs/restart。
- iCloud 同步 host metadata（凭据仍 Keychain / iCloud Keychain）。
- 菜单栏 mini monitor。
- 会话布局恢复。
- SFTP 目录同步。

### P2

- 团队 Vault 与共享 host。
- SSH certificate、FIDO2/security key 深度支持。
- Container shell。
- 容器文件浏览。
- 可视化历史趋势。
- 插件/脚本系统。
- Kubernetes 只作为远期独立产品线评估。

## 6. 非目标

- 不做 Prometheus/Grafana/Datadog 替代。
- 不安装远端 agent。
- 不默认开启 Docker TCP API。
- 不做完整 Portainer 替代。
- 不做 RDP/VNC/Serial 多协议管理套件。
- 不在 MVP 支持 Windows Server 管理。

## 7. 用户故事

### 7.1 看服务器概况

作为用户，我打开 Hostlight 后，可以在列表里看到所有服务器的在线状态、负载、磁盘、Docker 异常和传输任务，快速判断是否需要处理。

验收标准：

- 列表每台 host 有清晰 health indicator。
- 异常 host 可置顶。
- 指标超过阈值时有颜色和简短原因，不只显示红点。

### 7.2 查看详情和处理 Docker

作为用户，我点进一台服务器后，可以看到状态详情和 Docker 容器列表，并对容器执行 restart / logs / inspect。

验收标准：

- 无 Docker 权限时显示原因和修复建议。
- restart 前显示目标容器名和命令预览。
- 执行结果保存到 audit log。

### 7.3 快速传文件

作为用户，我可以把本地文件拖到远端目录，看到进度并在失败后重试，不必重新打开单独的 SFTP app。

验收标准：

- 支持上传、下载、取消、暂停、继续。
- 覆盖冲突必须确认。
- 传输失败显示 SSH/SFTP 错误原因和可操作建议。

### 7.4 执行快捷命令

作为用户，我可以对一台服务器执行预设命令，如 `docker compose ps`、`systemctl status nginx`、`tail -n 200 app.log`，并看到结构化输出。

验收标准：

- 命令模板支持变量。
- 高风险命令二次确认。
- 输出包含 exit code 和时间。

## 8. 信息架构

```mermaid
flowchart TD
  A["Sidebar: Workspaces / Groups / Tags"] --> B["Host List"]
  B --> C["Host Detail"]
  C --> D["Status"]
  C --> E["Docker"]
  C --> F["Files (SFTP)"]
  C --> G["Commands"]
  C --> H["Terminal"]
  I["Command Palette"] --> B
  I --> F
  I --> G
```

## 9. 数据模型

| 对象 | 字段 |
|---|---|
| Host | id, name, hostname, port, username, authRef, tags, environment, groupId, jumpHostId, defaultRemotePath, createdAt, updatedAt |
| CredentialRef | id, kind, keychainKey, displayName, lastUsedAt |
| HostSnapshot | hostId, sampledAt, latencyMs, cpu, memory, disk, network, dockerSummary, errors |
| DockerContainer | hostId, id, name, image, status, health, ports, cpu, memory, restartCount |
| TransferJob | id, hostId, direction, localPath, remotePath, size, transferred, status, error, createdAt |
| CommandSnippet | id, name, command, variables, riskLevel, allowedEnvironments, timeoutSec |
| CommandRun | id, hostId, snippetId, commandRendered, startedAt, endedAt, exitCode, stdoutRef, stderrRef |

## 10. 技术假设

- macOS：SwiftUI + AppKit escape hatches。
- SSH/SFTP：优先复用成熟库；必须支持 known_hosts、agent、key passphrase、keepalive。
- Terminal：优先嵌入成熟 terminal emulator 组件或封装 PTY/SSH channel；不要自研完整 VT emulator。
- Docker：MVP 通过 SSH 执行 `docker` CLI 或远端 Docker socket 权限检查；不开放 TCP Docker API。
- Status：Linux 通过 `/proc` 与标准命令采样；macOS/FreeBSD 仅基本状态。
- 分发：官网直发版本优先，App Store 版本后置；原因是 App Store 沙盒会限制 ssh-agent、`~/.ssh/config`、known_hosts、本地 shell 等高级能力。

## 11. 风险

| 风险 | 影响 | 缓解 |
|---|---|---|
| 凭据安全 | 极高 | Keychain、最小存储、明确隐私说明、不开云同步默认值 |
| 远程命令误操作 | 高 | 风险等级、命令预览、确认、审计、环境标签限制 |
| Docker 权限等同高权限 | 高 | 明示 docker group 风险；destructive action 延后 |
| 不同 Linux 发行版指标差异 | 中 | 只读 probe 模块化；不可用指标显示 unknown 而非假成功 |
| 终端实现成本高 | 中 | 复用成熟组件，MVP 终端不追求 iTerm2 全功能 |
| App Store 沙盒限制 | 中 | 官网版作为主发行渠道，App Store 版能力矩阵单独声明 |

## 12. MVP 发布标准

- 能稳定管理 20 台 host。
- SSH、status、Docker、SFTP、quick command 五条主链路均可闭环。
- 文件传输 1GB 文件可暂停/继续/失败恢复。
- Docker restart/logs/inspect 有审计记录。
- 无网络时 app 可打开并查看上次 snapshot。
- 任何凭据不出本机，除非用户显式开启同步。
