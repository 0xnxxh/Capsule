# 安全与隐私策略

状态：Draft  
最后更新：2026-07-08

## 核心原则

- SSH 是默认信任边界。
- 不安装远端 agent。
- 不默认开启 Docker TCP API。
- 凭据默认只存在本机批准的凭据源。
- 不上传服务器地址、用户名、命令输出、远端路径，除非用户显式开启相关同步或分享。
- 远程动作必须可预期、可取消、可审计。
- 失败必须显式暴露，禁止 silent fallback 和 mock success。

## Credential Reference

业务数据只能保存 Credential Reference，不保存 secret 本体。

必须定义：

- secret 存储位置。
- keychain key 命名。
- passphrase 是否保存。
- 删除 Host 时 Credential Reference 的处理。
- 导出、同步、备份时是否包含凭据。
- Debug logs 中如何避免泄露用户名、路径、fingerprint 以外的敏感信息。

## Known Host Verification

必须支持：

- 首次连接显示 host key fingerprint。
- 用户接受后记录 Audit Record。
- 用户拒绝后中止连接并记录 Audit Record。
- Host key changed 时显示强警告，中止默认连接。
- 不能静默接受未知或变化的 host key。

## Remote Probe

Remote Probe 是只读采集命令，但仍然会在远端执行，必须受控。

要求：

- 只允许 allowlisted commands。
- 每个命令有 timeout、parser、captured fields、redaction、raw-output retention rule。
- 不采集未声明字段。
- 不上传 probe 原始输出。
- 解析失败显示 unknown 和原因。
- Probe start、success、failure 都写入 Audit Record。

禁止：

- 使用会改变远端状态的 probe。
- 为了兼容性静默执行未知命令。
- 采集用户主目录、环境变量、进程参数等高敏内容，除非对应规格明确允许并解释风险。

## Remote Action

Remote Action 指 Hostlight 通过 SSH/SFTP 发起的、会改变远端状态或获取用户选择远端数据的操作。

所有 Remote Action 必须具备：

- 操作摘要。
- 目标 Host。
- 目标路径、容器或命令。
- Timeout。
- Cancellation 行为。
- 成功和失败状态。
- Audit Record 字段。
- Redaction 规则。

高风险动作必须具备：

- 命令预览或操作预览。
- 二次确认。
- Environment 限制。
- 禁止默认批量执行。

## Docker 权限

Docker socket 权限通常等价高权限，Hostlight 必须显式说明风险。

规则：

- 不自动修改远端用户权限。
- 不自动把用户加入 docker group。
- Destructive Docker Action 不进入 MVP。
- 非破坏性动作也必须写 Audit Record。
- 执行动作前显示容器名和命令预览。

## SFTP 安全

规则：

- 文件覆盖必须确认。
- 冲突策略必须由用户选择：skip、overwrite、rename、overwrite if newer。
- 本地文件访问遵守 macOS 授权。
- 远端 symlink、权限和磁盘空间错误必须明确显示。
- Transfer Job cancellation 不得留下假成功状态。

## Audit Record

MVP-0 必须记录：

- Connection attempt。
- Authentication failure。
- Known Host Verification accept/reject/change。
- Remote Probe start/success/failure。
- Last-Known View access。
- Credential Reference lifecycle。

后续功能继续记录：

- Docker Action。
- Transfer Job。
- Command Run。
- Terminal handoff。
- Import SSH Config。

Audit Record 必须可被用户查看，并定义 retention、redaction、export 和 deletion 行为。

## 隐私测量

产品指标不能默认突破本地优先承诺。

任何遥测或同步都必须先定义：

- 是否 opt-in。
- event name。
- 禁止字段。
- retention。
- export/delete 行为。
- user identity strategy。
- 关闭后是否停止采集和上传。

默认禁止上传：

- Hostname。
- IP address。
- Username。
- Command output。
- Remote path。
- Local path。
- Credential material。
- Raw probe output。
