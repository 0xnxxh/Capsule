# Capsule 验证矩阵

状态：Active
最后更新：2026-07-19
职责：定义可重复验证入口、受控集成边界和当前已验证基线。

## 状态解释

- 本页记录当前验证合同和最近一次已知通过的基线，不替代实时命令结果。
- 修改代码、脚本或关键文档后必须重新运行受影响检查。
- Real runtime/integration harness 会操作受控 fixture 或本机 Apple `container` service；仅在满足前提和授权时运行。

## 标准安全验证

```sh
scripts/verify.sh
```

该命令只组合非远端、非真实资源 mutation 的发布检查：

1. `scripts/policy-scan.sh`
2. `scripts/test.sh`
3. `scripts/build.sh --clean`
4. `scripts/package-app.sh`
5. `plutil -lint build/Capsule.app/Contents/Info.plist`
6. `codesign --verify --deep --strict build/Capsule.app`
7. `scripts/launch.sh --verify`

`launch --verify` 使用临时 `CAPSULE_DATA_DIR` 并在退出时清理。

该门还验证完整 `Sparkle.framework`、固定 GitHub feed、关闭 downloader profiling 和 app 内隔离启动。完整分发验证使用：

```sh
scripts/release-check.sh
```

它在标准门之上生成并验证 `Capsule-v<version>.dmg` 与 EdDSA-signed `appcast.xml`，并校验版本、GitHub Release URL 和签名字段。

## 开发期快速检查

| 目的 | 命令 |
|---|---|
| Debug build | `scripts/build.sh` |
| Clean debug build | `scripts/build.sh --clean` |
| 全量 unit tests | `scripts/test.sh` |
| 局部测试 | `swift test --filter <TestCase>` |
| Policy/secret scan | `scripts/policy-scan.sh` |
| Release app | `scripts/package-app.sh` |
| Release DMG | `scripts/package-dmg.sh` |
| Signed Sparkle appcast | `scripts/generate-appcast.sh` |
| Full distribution check | `scripts/release-check.sh` |
| Run packaged app | `scripts/launch.sh` |
| Rebuild and run | `scripts/launch.sh --rebuild` |
| Debug packaged app | `scripts/launch.sh --debug` |
| App logs | `scripts/launch.sh --logs` |
| Capsule telemetry | `scripts/launch.sh --telemetry` |
| Privacy-safe interaction diagnostics | `CAPSULE_PERF_DIAGNOSTICS=1 scripts/launch.sh --debug` |
| Isolated launch smoke | `scripts/launch.sh --verify` |

默认 `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer`，可由环境覆盖；脚本不得修改全局 `xcode-select`。

## Controlled integration 路由

先查看安全帮助：

```sh
scripts/test-integration.sh --help
```

| 模式 | 作用 | 主要边界 |
|---|---|---|
| `--ssh` | SSH auth/trust/probe/command 基线 | disposable loopback SSH fixture |
| `--terminal` | PTY、backpressure、watchdog、disconnect | disposable loopback SSH fixture |
| `--docker` | Docker 24/27 + Compose 2.24/2.32 read/mutation | run-scoped Docker-in-Docker fixture |
| `--benchmark` | 20 Host refresh benchmark | disposable SSH fixture |
| `--apple-runtime` | update fixture + real identity before/after | 不安装/更新真实 runtime |
| `--local-runtime-core` | system/container/image real controlled matrix | isolated app-root、run-ID resources |
| `--local-runtime-resources` | volume/network/registry/History/Diagnostics | loopback registry + temporary Keychain |
| `--local-runtime-ui` | packaged Local Runtime UI parity | isolated fixture root + real state snapshot |
| `--all-remote` | SSH、Command、Terminal、Docker matrix | 会启动受控 Apple container fixtures |

Router 只分派模式；不同 harness 保持各自 service、Keychain、resource inventory 和 cleanup contract。

## Unit 与 contract 覆盖

### CapsuleCore

- Metadata/Vault atomicity、backup/restore、schema/KDF/UUID validation。
- SSH auth/trust/probe、timeout/cancel、activity cleanup。
- Remote Command request/output/Audit/Snippet。
- PTY request/state/channel/backpressure/paste。
- Remote Docker discovery/read/mutation/impact/drift/freshness。
- Local process/streaming、Apple version/update、system/resource/image/registry action。
- Local Runtime metadata、History、Diagnostics 和 privacy projection。

### CapsuleApp

- AppModel Host/Remote Docker/Terminal/Local Runtime flow。
- Swift Observation focused-owner source policy、Streaming→Workspace 失效隔离、retained refresh success/failure/cancel、75ms stream coalescing/final flush/late-event rejection。
- Design system、locale、theme、sheet/window、hit target。
- Responsive sidebar/context/workbench。
- Host/Security、Command/Terminal、Docker/Compose、Local Runtime、Tools/Settings presentation。
- Offline terminal bridge/resource safety。
- Brand asset 和 packaged icon contract。

## UI 与 accessibility matrix

生产 SwiftUI app 至少覆盖：

- 760、960、1180、1440 width；
- System/Light/Dark；
- English/简体中文；
- 200% text 和 Reduced Motion；
- keyboard focus、selection、Escape、default action；
- VoiceOver label/identifier、modal background hiding、focus return；
- short-window resizable sheet 和滚动 footer；
- current/stale/Last-Known/partial/failure/review/outcome。
- retained refresh 不清空列表/selection/filter/inspector，refreshing 期间 mutation disabled；recoverable notice 不阻塞 navigation。
- Standard/elevated operation 从 review 到 dispatch 只需一次最终按钮；不可逆/data-loss 需精确 target proof；Escape/default action/focus return 保持可用。

性能采样使用受控 fixture，在同一 packaged build 上对常用导航与刷新反馈各重复 20 次；记录 p50/p95 和 opt-in body event count。目标 p95 `<= 100ms`。未完成当前构建测量时不得沿用历史数字。

旧 React/Vite prototype 不属于验证输入。

## 当前已知通过基线

2026-07-13 的 Gate 8 release QA 与后续 shell/brand polish 验证了：

- 完整 CapsuleCore/CapsuleApp unit suite 0 failure；受控 integration 在未启用环境时显式 skip。
- Docker 24.0.9 + Compose 2.24.7、Docker 27.5.1 + Compose 2.32.4 两条受控 lane。
- SSH authentication/trust/command/PTY、timeout/cancel/large-output/cleanup。
- Apple runtime Gate 5–7 controlled matrix、临时 Keychain 恢复和零 run-scoped residue。
- 连续 benchmark、policy/secret scan、clean build、release package、plist、codesign 和 isolated launch。
- 最终 UI/UX audit 无未解决 P0/P1/P2。

### 本次整理验证

2026-07-13 项目文件整理后，新的 `scripts/verify.sh` 再次完整通过：policy/
secret scan、全量 unit、clean debug build、release package、Info.plist、codesign
和隔离 launch 均成功；App test suite 为 111 tests、2 个受控 integration skip、
0 failures。Markdown link、旧路径、脚本语法/路由/executable mode 和 Graphify
source existence 也独立验证通过。

本任务或后续任务完成时，以实际新执行结果更新该段；不要保留逐 Gate 重复报告。

### 2026-07-19 交互性能修复

最终 `scripts/verify.sh` 通过：source policy/secret scan、CapsuleCore 365 tests（36 个受控环境 skip）、CapsuleApp 126 tests（2 个受控环境 skip）、clean debug build、production package、Info.plist、codesign 和 isolated launch 均为 0 failure。

当前已打包应用的 Local Runtime fixture 完成 20 次真实刷新点击：20/20 产生 retained-refresh feedback，p50 `21.41ms`、p95 `25.09ms`、最大 `29.64ms`；当前 PID 记录到 42 次 Local Runtime body evaluation（2.1/点击）和 5 次仅发生在启动阶段的 Workspace evaluation，刷新点击没有追加 Workspace body evaluation。相同构建交替执行 Hosts/Local Runtime 导航 20 次：20/20 产生 feedback，p50 `46.99ms`、p95 `80.26ms`、最大 `80.48ms`。Observation tracking unit test另行证明 Streaming owner 更新不触发 Workspace owner。Light/简体中文 retained-refresh 与 Dark/简体中文 irreversible review 截图确认旧 truth 保留、无全页 loading、通用 confirmation toggle 已移除、target identity proof 生效。

真实 SSH/Docker/Apple runtime integration 未在本任务运行，因为这些 lane 需要独立授权；现有 unit/contract 与 packaged fixture 证据不替代该授权边界。

## 失败处理

- 任一安全/secret/policy scan 失败：停止发布，不用排除规则隐藏真实问题。
- Integration cleanup 失败：保留 run-scoped evidence，先恢复 service/Keychain/resource state。
- 环境缺少 Apple `container`、Xcode component 或授权：标记 verification gap，不写成通过。
- Test skip 只有在测试本身明确声明受控环境未启用时可接受；不能用 skip 代替应运行的 unit test。
