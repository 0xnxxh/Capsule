# Gate 3 Remote Docker Read Path Evidence

版本：Gate 3 read-only
日期：2026-07-11
基线：`main` `4e40b95e7f8af0a00401b6ab48a1bc8c88a59e56`
决策：Go / Verified

## 范围

- 独立 `RemoteDockerAdapter` 唯一拥有 typed read command rendering、Docker/Compose version detection、required-flag capability probes、parser 与 capability mapping。
- 通过现有 Host SSH transport 读取 Docker binary、daemon/Engine/API、Compose、images、all containers、one-shot stats、Compose projects/services/containers。
- Logs、ports、inspect 与 Compose config summary 是 Host/resource-bound typed on-demand read。
- 每个 request/result/resource 绑定 Host ID；sampled result/resource 携带 `sampledAt` 与 capability schema/version。
- Runtime truth 只作内存 sampled snapshot；failure 保留 Last-Known 并标记 stale/error，不新增权威资源数据库。
- Gate 3 严格只读；没有 Docker TCP API、sudo fallback、自动安装、socket/group 权限修改、legacy `docker-compose` fallback 或 Gate 4 mutation。

## 版本矩阵与 fixture

| Lane | Docker Engine/CLI | Compose | 结果 |
| --- | --- | --- | --- |
| minimum verified | 24.0.9 | 2.24.7 | Core 4/4、App parity 1/1、PASS |
| representative newer | 27.5.1 | 2.32.4 | Core 4/4、App parity 1/1、PASS |

- Fixture 为 Apple `container` 编排的 run-scoped `docker:dind` Linux VM，使用真实 Docker daemon、OpenSSH、`vfs` storage driver 与 Docker 官方 Compose release asset/checksum。
- Deterministic seed：`capsule-fixture:1`、`capsule-running`、`capsule-stopped`、bounded/large logs、port binding、Compose `capsule-demo` 的 `web`/`worker`。
- Failure users/hosts 覆盖 binary missing、daemon stopped、permission denied、old/unsupported/malformed output、Compose unavailable 与 slow command。
- 未使用个人或生产服务器；最终 cleanup 后仅保留用户环境原有的 Apple `buildkit` VM，没有 run-scoped Capsule fixture/container/image/process。

## 自动验证

| 命令/检查 | 结果 |
| --- | --- |
| `scripts/build.sh --clean` | PASS；clean debug build |
| `scripts/test.sh` | PASS；CapsuleCore 174 tests、20 fixture-dependent skips、0 failure；CapsuleApp 26 tests、1 fixture-dependent skip、0 failure |
| `scripts/test-integration.sh --docker` | PASS；两条 Docker/Compose lane 的真实 SSH discovery、read parity、failure taxonomy、protected key、timeout/cancel/large-output/cleanup、App parity |
| `scripts/test-integration.sh` | PASS；Gate 0–2 SSH/Remote Command/Terminal regression、两条 Docker/Compose lane、changed-host 与 secret isolation |
| `scripts/secret-scan.sh` | PASS；source policy 与 git-diff secret scan |
| `scripts/package-app.sh` | PASS；release app generated and ad-hoc signed |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| `codesign --verify --deep --strict --verbose=2 build/Capsule.app` | PASS；valid on disk and designated requirement satisfied |
| `scripts/launch.sh --verify` | PASS app-launch with isolated data directory |
| `git diff --check` | PASS |

Unit coverage includes typed rendering、version/capability parsing、all resource parsers、malformed/partial/wrong-Host data、fresh/stale/Last-Known state、Docker-domain/SSH failure mapping、Audit、timeout/cancellation 与 zero-resource cleanup。

## CLI parity evidence

对每个 version lane，Core/App integration 在同一 Host sampling window 比较：

- Docker CLI/Engine/API 与 Compose version。
- image IDs、all container IDs/names/states。
- one-shot stats、ports、inspect full ID。
- Compose projects、services、containers 与 resolved config summary。

最终 packaged UI smoke 使用 Docker 27.5.1 / API 1.47 / Compose 2.32.4 fixture：

- UI 持续显示 `Gate 3 Docker Fixture · capsule@127.0.0.1:39331 · development` 与 `Current sample`。
- UI 显示 1 个 `capsule-fixture:1` image；6 个 containers：`capsule-demo-web-1`、`capsule-demo-worker-1`、`capsule-large-log`、`capsule-log`、`capsule-stopped`、`capsule-running`。
- CLI 同时输出相同 image、container name/state 集合与 Compose `capsule-demo` `running(2)`。
- UI Inspect 的 `capsule-running` full ID 为 `010e4e117646d2feb2e2356cdec5a050d51247095f3d5d621c15c74f66002079`，与同一 fixture CLI `docker inspect --format '{{.Id}}' capsule-running` 完全一致。
- UI Compose summary 显示 services `web, worker`、containers `capsule-demo-web-1, capsule-demo-worker-1`、network `default`、无 volumes，与 fixture config/CLI 一致。

## 安全与失败边界

- UI 只提交 typed operation/resource identity；Docker shell string 仅由 adapter 生成，未暴露 Remote Command 输入作为 Docker 路径。
- binary missing、daemon unavailable、permission denied、Compose unavailable、unsupported version/output、parser failure 与 SSH trust/credential/transport/timeout/cancellation 分别建模；无 silent fallback、mock success 或“空数据即成功”替代。
- 主刷新 output policy 为 stdout 4 MiB / stderr 1 MiB / combined 5 MiB；detail read 为 8/1/9 MiB；默认 operation timeout 30 秒并支持 cancellation。
- Host selection/edit/delete、Vault lock、restore、scene inactive 与 shutdown 会取消 Docker work并等待 coordinator/transport/session/Audit cleanup；late result 不能跨 Host 发布。
- Audit 只保存 allowlisted Host/request/operation/failure/duration summary，不保存 Docker raw output、inspect/config/log content 或 credential material。

## 已知限制与剩余风险

- 最低支持 floor 是经验证的 Docker 24.0.9 / Compose 2.24.7；更旧版本或 required flags 缺失会显式 unsupported，不提供脆弱文本 fallback。
- Compose 不可用不会阻止 Docker-only read，但 Compose 区域会显示明确 unavailable reason。
- Stats 是一次性采样，不是 streaming telemetry；logs 固定 tail 500 且不 follow。
- Runtime snapshot 不跨 app restart 持久化；重启后需手动 refresh，这是避免第二套权威数据库的有意边界。
- Gate 4 mutation、interactive container exec、background multi-Host Docker polling、events、registry 与 Local Apple Container 均未实现。
- Release package 当前为 ad-hoc signed；notarization 仍属于 1.0 分发门，不是 Gate 3 read-path 功能门。

## Trellis 与 Git 状态

- Parent：`.trellis/tasks/07-11-gate3-remote-docker-read-path/`
- Parent 与 Core Adapter、Integration/Fixtures、UI/Verification 三个 child tasks 已归档至 `.trellis/tasks/archive/2026-07/`。
- 工作提交：`4712b04 feat: add remote Docker read path`；未 push。
