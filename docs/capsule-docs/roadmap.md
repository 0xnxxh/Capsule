# 路线图

## 交付原则

- 每个 milestone 都必须能独立演示。
- 每个 mutation action 都必须有 command preview。
- 每个 destructive action 都必须有 impact confirmation。
- 每个阶段结束都要做 CLI parity smoke test。

## Phase 0: Discovery and proof of control

目标: 证明 GUI 可以可信地发现 Apple `container` 环境并执行最小命令。

范围:

- 创建 SwiftUI macOS app skeleton。
- CLI binary discovery。
- Version/system status detection。
- Capability snapshot。
- CommandRunner with argv execution。
- Command history in memory。
- Diagnostics panel。

验收:

- 未安装 `container` 时显示清晰 blocked state。
- Service stopped 时能显示 `container system start` preview。
- Service running 时能列出 system status 和 version。
- 命令失败展示 exit code 和 stderr。

## Phase 1: Containers MVP

目标: 覆盖开发者最高频 container 操作。

范围:

- Containers list。
- Container inspector。
- Start/stop/kill/delete。
- Logs view。
- Exec shell handoff。
- Inspect JSON。
- Refresh and stale state。

验收:

- 能从 GUI 查看 running/stopped containers。
- 能停止并删除 selected container。
- 删除前显示 container name/id/status。
- Logs 可 follow、pause、copy。
- Exec command 可复制或打开 Terminal。

## Phase 2: Run Container workflow

目标: 让用户不用查文档也能安全生成 `container run`。

范围:

- Run Container sheet。
- Image/name/command/env/ports/volumes/resources/network/platform。
- Advanced flags。
- Validation。
- Full command preview。
- Run result and affected resource refresh。

验收:

- 能从 `nginx:latest` 创建并运行 web container。
- 端口映射可访问。
- Command preview 与实际 argv 一致。
- Secret-looking env values 在 history 中 redacted。

## Phase 3: Images and build

目标: 覆盖 image pull/build/tag/push/delete 的日常工作。

范围:

- Images list。
- Pull image。
- Build image workflow。
- Streaming build output。
- Tag/push/delete。
- Save/load if supported by current CLI。
- Image inspect。

验收:

- 能 pull public image。
- 能从 sample Dockerfile build image。
- Build failure 保留 stderr/stdout 并可复制命令。
- 删除 image 前显示是否 in use。

## Phase 4: Volumes, networks, registries

目标: 补齐本地 runtime 资源管理闭环。

范围:

- Volumes list/create/delete/inspect/prune。
- Networks list/create/delete/inspect/prune。
- Registry login/logout。
- Registry status display。
- Resource dependency hints。

验收:

- In-use volume deletion 默认阻止或强 warning。
- Network deletion 显示 attached containers。
- Registry login 不把 secret 写入 command history。

## Phase 5: Alpha polish

目标: 达到可给真实开发者试用的质量。

范围:

- Dashboard。
- Command History。
- Diagnostics export。
- Keyboard shortcuts。
- Menu bar status。
- Dark mode visual QA。
- Empty/error/loading/stale states。

验收:

- 新用户 3 分钟内跑起 nginx。
- 主要 workflows 支持 keyboard。
- Diagnostics bundle 可定位 command、exit code、stderr。
- 多窗口大小下无明显布局重叠。

## Phase 6: Beta

目标: 扩大测试并验证是否需要 P1 功能。

范围:

- Saved run presets。
- Recent images。
- Better stats charts。
- File copy UX。
- Finder and Terminal integration。
- Auto update check for app, not for Apple `container` itself。

验收:

- 10 个外部用户完成 smoke script。
- 收集失败日志并修复 P0/P1 bugs。
- 明确 1.0 是否加入 project/compose-like 视图。

## Phase 7: 1.0

目标: 稳定本地 Apple Container GUI。

范围:

- Signed and notarized macOS app。
- Complete onboarding。
- Stable CLI compatibility matrix。
- Public documentation。
- Issue template and diagnostics attachment flow。

验收:

- 安装、首次启动、system detection、run/build/logs/delete 全路径稳定。
- 所有 destructive actions 已有 impact confirmation。
- 所有 command preview 覆盖 mutation actions。
- 没有已知 secret persistence bug。

## Backlog

### P1

- Saved run presets。
- Command palette。
- Menu bar quick actions。
- Finder mount reveal。
- Terminal.app deep handoff。
- Stats sparklines。
- DNS/property editor。

### P2

- Project view。
- Compose-like local grouping if Apple `container` ecosystem develops standard workflow。
- Remote context。
- Kubernetes view。
- Extension system。

### 不建议进入 1.0

- RBAC。
- Team accounts。
- Cloud sync。
- Built-in registry。
- AI assistant。
- Enterprise policy engine。

## 验证脚本

每个 milestone 都用同一条 smoke path 验证。

1. Detect system。
2. Start service if stopped。
3. Pull `nginx:latest`。
4. Run `nginx` with host port。
5. View logs。
6. Exec shell or copy exec command。
7. Inspect container。
8. Stop container。
9. Delete container。
10. Build sample image。
11. Delete image。
12. Export diagnostics。

## 决策门槛

### 是否进入实现

进入实现前需要确认:

- 目标技术栈: SwiftUI native app or web shell。
- 项目名称。
- 是否只支持 macOS 26+。
- 是否以 CLI adapter 作为唯一 MVP runtime path。
- 是否接受不做 Kubernetes/Compose 的 MVP 范围。

### 是否加入高级功能

任何新功能必须满足至少两个条件:

- 高频使用。
- 能回指 Apple `container` 当前稳定命令。
- 不显著增加 onboarding 复杂度。
- 不需要保存敏感信息。
- 不把产品带向 Docker Desktop/Portainer 的复杂度。
