# Gate 8 Commands & Terminal 验证证据

状态：Verified / Archived
日期：2026-07-13

## 范围

本 child 将 Remote Command composer、immutable review、执行中/取消与结构化结果，
以及 Interactive SSH Terminal toolbar、连接/失败/重连、paste review、truncation、
handoff 和 outcome 迁移到 Precision Workbench shared surfaces。

Remote Command 仍通过 `RemoteCommandService` one-shot SSH exec；Terminal 仍通过
`SSHTerminalService` SSH PTY。两条路径没有合并为通用 runner。Preview、确认、Trust/
passphrase resume 与实际执行继续持有同一个 immutable request；Terminal reconnect
创建新 request ID，并把当时 live terminal size 固化为新 request 的 initial size。

## 自动化证据

| 命令 | 结果 |
| --- | --- |
| `swift test --filter 'CommandTerminalPresentationTests\|TerminalEmulatorAdapterTests\|AppModelTerminalTests'` | PASS，20 tests，0 failure。 |
| `scripts/test.sh` | PASS；CapsuleCore 与 CapsuleApp 全量 unit 0 failure（controlled skips 保持既有）。 |
| `scripts/test-integration.sh` 的 Gate 0–2 前半矩阵 | PASS；Remote Command 全部受控 SSH/APT cases 与 8 条 Terminal PTY/resilience cases 均通过；随后在进入无关 Docker lane 前停止。 |
| `scripts/build.sh` | PASS，debug build。 |
| `scripts/secret-scan.sh` | PASS，source policy 与 git-diff secret scan。 |
| `scripts/package-app.sh` | PASS，release app bundle。 |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS。 |
| `codesign --verify --deep --strict build/Capsule.app` | PASS。 |
| `scripts/launch.sh --verify` | PASS，isolated `CAPSULE_DATA_DIR` launch。 |

聚焦回归固定以下合同：

- output policy 以 exact binary limits（MiB）投影；stdout/stderr/combined 分离；
- review 保留并提交同一 `RemoteCommandExecutionRequest`，没有二次渲染；
- 15 类 `SSHTerminalFailure` 都有 English/简体中文 copy；
- live terminal size 不修改当前 request，reconnect 才把该 size 写入新 request；
- transport start failure 与 emulator failure 分离，WebView dispose 不产生假失败；
- owned surfaces 不回退到 system alert、confirmation dialog、default segmented picker
  或 bordered prominent style。

受控 SSH 证据覆盖 structured stdout/stderr、non-zero exit、invalid UTF-8、output limit、
timeout、active cancellation、Trust/authentication、unsaved protected-key passphrase、
controlled APT update success/non-zero/cancel；PTY 覆盖 shell round trip、resize、UTF-8/
control bytes、remote exit、Trust/auth/transport、cancel cleanup、passphrase same-request、
handshake timeout、large-output backpressure、inactivity watchdog、PTY rejection 与
controlled network disconnect。所有对应 cleanup assertions 通过，secret isolation PASS。

## 打包 UI 与 Design QA

所有 UI launch 使用 `/tmp/capsule-gate8-commands-terminal/` 隔离数据。创建的 Vault、
Host 与测试 password 只存在于该目录，未进入源码、diff、Audit 可读文本或截图。

- Dark/English command composer 显示 manual/Snippet source、final-request risk、command、
  timeout、1 MiB stdout、1 MiB stderr、2 MiB combined 与 secret boundary；窄内容区使用
  `ViewThatFits` 保证 Review action 不被裁切。
- immutable review 展示 Host/address、environment、risk、timeout、exact executable、
  binary output bounds、primary acknowledgement 与 high-risk elevated acknowledgement；
  disabled/default actions、Escape cancel 与 background isolation 可达。
- Terminal unavailable-host fixture 显示 toolbar identity/live size、explicit transport
  failure category、structured outcome、Reconnect/Close、non-persistent transcript 与
  paste-safety footer；没有把 transport failure 包装成 empty/success。
- accessibility tree 暴露 `command.composer`、`command.review`、`command.result`、
  `terminal.workspace`、`terminal.paste.review` 与 `terminal.handoff.review`。

`docs/design/prototype/evidence/command-review.png` 与原生 review 使用相同信息状态进行
并排审查。原生版本保留 prototype 的 modal hierarchy、四项 request facts、exact command、
output limits 与 footer actions，并强化为风险提升双确认。首轮发现 composer action 在约
1229px window 的窄 Host content column 被裁切，已改为响应式纵向 fallback 后复测。

截图保存在 archived child 的 `research/` 目录：

- `native-command-composer-dark-en.jpeg`；
- `native-command-review-dark-en.jpeg`；
- `native-terminal-failure-dark-en-final.jpeg`。

没有未解决的 Commands & Terminal P0/P1/P2。

## 安全与兼容结论

- command draft/secret variable 仍是 view-local；actual command/output 不持久化；Audit
  继续只写 allowlist summary。
- Trust/passphrase resume 不重建 request；one-time passphrase 仍在 async suspension 前
  copy + clear。
- Terminal transcript 不持久化；offline xterm resources、checksum/license、strict bridge
  schema、backpressure、paste exact bytes 与 navigation/network side-effect tests 保持通过。
- handoff 只通过 `URLComponents` 传递已验证 ssh destination，不传 Vault secret 或 command。
- 无 metadata schema、依赖、AppKit/WebKit 边界扩大、真实远端或生产 runtime mutation。
