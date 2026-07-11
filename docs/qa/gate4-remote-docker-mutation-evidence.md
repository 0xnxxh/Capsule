# Gate 4 Remote Docker and Compose Mutation Evidence

版本：Gate 4 typed mutations
日期：2026-07-11
基线：`main` `50b35ed00809d250f13af038ad46375ea89e534b`
决策：Go / Verified

## 实现范围

- Container：start、stop、restart、kill、remove、non-interactive exec。
- Image：pull、tag、remove、dangling/all-unused prune。
- Compose：pull、detached up、down、start、stop、restart、bounded non-follow logs。
- `RemoteDockerAdapter` 唯一拥有 mutation command rendering、required `--help` probes、capability mapping 与 parser；UI/AppModel 不包含 Docker mutation shell string。
- `prepare` 重新读取 Host CLI truth，生成 Host/resource/capability/baseline-bound immutable request + structured impact；confirmation 绑定完整 plan。
- `mutate` 在 dispatch 前重新验证 Host、credential、known-host、capability、resource/project、dependencies、Compose config 与 rendered command。drift fail closed。
- mutation 后不乐观修改 cache；重新采样 CLI truth 并报告 not dispatched、verified、executed but unconfirmed、outcome unknown。

## Mutation / Impact / Confirmation 合同

- 所有 typed request 绑定 Host value/ID、resource or project identity、capability version、baseline `sampledAt`、timeout 与 bounded output policy。
- destructive impact 展示 target type/name/id/state、affected count、dependencies、in-use、force、remove volumes/orphans、force recreate、irreversibility、data-loss risk 与 recovery guidance。
- Compose impact 展示 projects、services、containers、networks、volumes；image remove/prune 展示 in-use dependencies 与 candidate set。CLI 不能可靠预先给出实际 reclaimed bytes 时显示 unknown，执行结果保留 Docker 自报 output。
- 每个 action 都有 preview confirmation；elevated action 需要第二确认。目标或依赖变化返回 `stateDrift`，原 plan 不可继续。
- Container exec 只接受 executable 与逐行 argv；不提供 stdin、environment injection、shell textarea、interactive flag 或 PTY。

## Capability matrix

| Lane | Container | Exec | Image | Prune | Compose | Logs |
| --- | --- | --- | --- | --- | --- | --- |
| Docker 24.0.9 / Compose 2.24.7 | required help flags present | argv/non-PTY | required help flags present | `--all --force` | required help flags present | bounded `--tail` |
| Docker 27.5.1 / Compose 2.32.4 | required help flags present | argv/non-PTY | required help flags present | `--all --force` | required help flags present | bounded `--tail` |

- Docker official CLI reference pages for all 17 surfaces were rechecked on 2026-07-11 (HTTP 200).
- Actual fixture `--help` output is captured per lane before tests. Version alone is not treated as capability proof.

## 自动验证

| 命令/检查 | 结果 |
| --- | --- |
| `scripts/build.sh --clean` | PASS；107.80 秒 |
| `scripts/test.sh` | PASS；Core 217（26 skipped），App 33（2 skipped），0 failures |
| `scripts/test-integration.sh --docker` | PASS；Docker 24.0.9/Compose 2.24.7 与 Docker 27.5.1/Compose 2.32.4 全部 read/mutation lanes |
| `scripts/test-integration.sh` | PASS；Gate 0–4 SSH/Command/Terminal/Docker 全回归、changed-host 与 runtime secret isolation |
| `scripts/secret-scan.sh` | PASS；source-policy 与 git-diff secret scan |
| `scripts/package-app.sh` | PASS；155.31 秒，生成并 ad-hoc sign `build/Capsule.app` |
| `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| `codesign --verify --deep --strict --verbose=2 build/Capsule.app` | PASS；valid on disk / Designated Requirement satisfied |
| `scripts/launch.sh --verify` | PASS；`PASS app-launch` |
| `git diff --check` | PASS |

## Unit and AppModel evidence

- Typed rendering/validation/capability/output policy for every action, token/timeout/service/reference bounds and malformed data.
- Exact container inspect / Compose config impact, image reference canonicalization, dangling vs all-unused prune, elevated flags, recovery/data-loss fields.
- Immutable confirmation binding, Host/capability/state/replacement/dependency/cross-project drift, fail-closed missing impact and allowlisted Audit.
- Postcondition verification, non-zero partial result, remote exit 0 + refresh failure, malformed refresh, cancellation/timeout/large output unknown outcome.
- AppModel review/execute publishes same-Host refreshed truth; trust/passphrase resume retains exact intent or plan/confirmation; Host selection clears pending mutation; unknown outcome remains visible.

## CLI parity / destructive fixture evidence

- Fixture policy：只允许 `127.0.0.1`、known lane 和 `g4-<pid>` run ID；全部 resources 使用 `capsule-g4-*` prefix 与 `capsule.fixture.run` label。
- 每个 destructive test 前 reset；只删除 run-scoped containers/images/project/network/volume。最终 `fixture-control assert-empty` 与 coordinator/transport/session activity 必须为 0。
- Matrix 覆盖全部 container/image/Compose actions、real SSH、partial Compose application、timeout、cancellation、large output、post-refresh failure、malformed output 与 cleanup。
- App integration 对 controlled stopped container 执行 start/stop；`RemoteDockerPresentation` outcome/snapshot 与同一 Host direct CLI state 对账。
- Packaged Docker 24 UI smoke：隔离 `CAPSULE_DATA_DIR`，确认 fixture host key，执行 container start；UI 显示 verified，direct CLI 为 `running`。
- Packaged Docker 27 UI smoke：image tag 后对 exact `ui-tagged:1` destructive preview/confirm/remove；UI 输出 `Untagged`，direct CLI 证明该 tag 消失且同 digest 原 alias 保留。Compose worker stop/start 的 project/services/container/network/volume impact、UI verified 与 direct CLI state 一致。
- UI smoke 发现并修复同 digest 多 tag 使用相同 SwiftUI identity 与 image remove 渲染 digest 的问题；最终合同使用 Host + image ID + exact reference，integration/unit 回归覆盖 alias 保留。
- 大输出验证发现并修复 NIOSSH child close/window-adjust 竞争：overflow 后停止累积、等待正常 channel terminal 再发布 explicit output-limit failure；双版本矩阵与完整 integration 不再触发 fatal assertion。

## Cancellation and unknown outcome

- pre-dispatch cancellation 是 not dispatched。
- 可能 dispatch 后的 local cancellation/timeout/transport or output failure 是 outcome unknown；Capsule 尝试 safe refresh，但即使 refresh 成功也不把未知 dispatch 重新标为 verified。
- remote result 已收到但 post-refresh 或 typed postcondition 不成立时是 executed but current truth unconfirmed。
- UI 明示 cancellation does not roll back remote work，并保留 bounded stdout/stderr/exit/duration 与 fresh/Last-Known truth 的区别。

## 已知限制与剩余风险

- 只支持经验证的 Docker 24.0.9/Compose 2.24.7 floor 及满足 required probes 的 Host；无 legacy `docker-compose` fallback。
- Interactive container exec 未实现；若未来需要 PTY/stdin/Terminal 复用，必须升级独立 ADR。
- Registry authentication、background/multi-Host mutation queue、event stream 和 persistent command history 不在 Gate 4。
- Image reclaimable bytes 执行前无法从当前 read contract 精确计算；preview 显示 candidate objects/count 与 unknown bytes，实际 Docker result output 提供 reclaimed report。
- Release package 为现有 ad-hoc signing；notarization 不属于 Gate 4。
- Output-limit failure 对会正常结束的 bounded CLI 等待 remote channel terminal；不终止 producer 仍由 request timeout/cancellation 主动关闭，因此不会以无限等待换取安全。

## Trellis 与 Git 状态

- Parent：`.trellis/tasks/archive/2026-07/07-11-gate4-remote-docker-compose-mutations/`
- Parent 与 Children（Mutation Core、Impact Preview、Integration Fixtures、UI/Verification）已归档至 `.trellis/tasks/archive/2026-07/`。
- 用户批准后创建工作提交 `83c23f6`；未 push。
