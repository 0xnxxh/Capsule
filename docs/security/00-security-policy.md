# Capsule 安全策略

状态：Active
最后更新：2026-07-19
职责：定义生产实现必须保持的 trust、secret、execution、storage 和 verification 边界。

## 安全目标

- Secret 只在必要 owner 和最短生命周期内存在。
- 每个操作绑定明确 target、identity、capability 和 user intent。
- 错误和不确定性显式暴露；禁止 silent fallback、mock success 和虚假 rollback。
- Runtime CLI 是资源真值；缓存不能绕过 fresh validation。
- Timeout/cancel 返回后不遗留 owned process、transport、channel 或 secret pipe。

## Secret 分类与 owner

| Secret | Owner | 禁止位置 |
|---|---|---|
| Vault master password | 当前解锁流程内存 | metadata、日志、Audit、持久化 token |
| SSH password/private key/passphrase | Capsule Encrypted Credential Vault | Host metadata、Audit、History、默认 backup |
| 一次性 unsaved passphrase | 当前 View/request | async mutable state、持久化、日志 |
| Apple registry password/token | Apple CLI Keychain；Capsule typed stdin handoff | Capsule Vault、argv、environment、preview、result、History |

禁止 hard-code secret、private key、token 或 canary 到产品源码/资源/diff。

## Encrypted Credential Vault

- Argon2id 1.3 + XChaCha20-Poly1305-IETF，随机 salt/nonce，versioned envelope 和 AAD。
- Master password 和等价 unlock material 不持久化。
- Unknown format、KDF 越界、authentication failure 或 decode failure 显式 damaged/wrong-password，不 silent migrate。
- Vault 与 metadata 使用 `0600` 文件、同目录 staged write、fsync/atomic replacement。
- Restore 在写入前验证 envelope、KDF、UUID 和 credential kind；失败不改变旧状态。

## SSH Trust 与 Authentication

- 每次 dispatch 前重新读取 current Host、Credential 和 Known Host。
- 首次 key 由用户确认；changed key 阻断；不得 auto-accept。
- 不新增 Keychain 或 `ssh-agent` silent fallback。
- 认证/Trust resume 必须绑定原 immutable request；Host edit/delete、Vault lock、restore 和 shutdown 取消相关 operation。
- Protected-key passphrase preflight 必须先于 preparing/executing presentation；passphrase 与 Trust 不能叠加为两个阻塞层，恢复时继续原 immutable request/plan。

## Remote Command 与 Terminal

- Remote Command preview 与 actual request 同源，输出 bounded，stdout/stderr/status/duration 分离。
- Start Audit 失败阻止发送；terminal Audit 不含命令、变量、输出或 secret。
- PTY 与 one-shot exec 分离。
- Terminal transcript/input/output 默认不持久化；offline emulator 拒绝 network/navigation/new-window/link side effect。
- Paste/control input 经过 native policy；resize、backpressure、watchdog 和 cleanup 必须可测试。

## Remote Docker/Compose

- 只通过已验证 Host SSH transport 和 typed adapter，不使用 Docker TCP API。
- UI 不构造 command；adapter 拥有 version/capability/parser/rendering。
- 禁止 auto sudo、chmod socket、修改 group、安装 Docker/Compose 或 legacy silent fallback。
- Mutation 必须经过 plan、impact confirmation、drift check 和 post-action truth。最终按钮可作为显式 confirmation；不可逆/数据丢失需 target identity proof，不能跳过 Core validation。
- Cancellation/timeout 若可能已 dispatch，结果为 unconfirmed/unknown，不宣称 rollback。

## Local Process 与 Apple container

- 只运行 absolute executable URL + argv + allowlisted environment。
- 禁止 `/bin/sh -c`、PATH launcher、完整环境继承、generic stdin/PTY。
- 输出、timeout、termination 和 cleanup 有界且 typed。
- App 层 75ms stream coalescing 只合并已限界事件；不得改变 Core backpressure、truncation、字节计数、cancel cleanup 或终态。
- Apple install/update 只接受 allowlisted official metadata/asset/digest/signature；Capsule 不收集管理员密码，不运行 silent sudo。
- System Installer handoff 不等于 update success；必须重新读取 binary/version/service truth。

## Registry Secret Boundary

- Apple CLI Keychain 是 registry secret 唯一 owner。
- `LocalRegistrySecretInputRunner` 只接受 typed login request；spawn 后写入 child stdin 并立即关闭。
- Secret 不进入 argv、environment、error、preview、result、Audit、History、Diagnostics、metadata、backup、fixture evidence。
- Logout 在 dispatch 前要求 endpoint/account identity 精确匹配。
- 真实 authenticated integration 仅允许 loopback registry + 独立临时 Keychain，并完整恢复 default/search-list。

## Runtime Truth 与 Mutation

- Remote Docker 和 Local Runtime snapshot 携带 target、CLI/capability identity、`sampledAt`、availability 和 issue。
- Preview/confirmation 后重新验证 target、binary、service、resource、dependency 和 credential identity。
- Exit 0 不自动表示 verified；结果使用 typed outcome。
- Post-refresh failure 可以保留旧 snapshot，但必须显示 truth 未重新确认。

## Audit、History 与 Diagnostics

- Audit 记录安全/生命周期事件；History 记录 redacted Local Runtime action；两者不混用。
- 禁止保存 raw command、argv、stdin、stdout/stderr、Terminal transcript、inspect JSON 或 secret。
- 用户导出的 Diagnostics 是 versioned privacy-safe JSON，排除 Host/IP/username/path 和 raw payload。
- 性能诊断默认关闭，只允许固定 surface/interaction 名和数值；禁止 Host、target、command、path、secret、stream/output 或任意 raw payload。

## 文件与输入安全

- 数据目录/文件保持 `0700`/`0600`。
- 所有外部/用户输入在 owner 边界校验；command/path 不通过 shell interpolation。
- 文件 restore、build context 和 export 校验路径逃逸、symlink、size、schema 和 identity。
- Failed write/restore 不创建空库、旧路径 fallback 或部分提交。

## 发布安全门

Sparkle 更新边界：

- Sparkle 固定为审查过的 2.9.3；feed 只允许 `0xnxxh/Capsule` 的 GitHub Releases HTTPS appcast。
- appcast DMG 必须由项目独立 EdDSA private key 签名；应用仅嵌入公钥并关闭 downloader system profiling。
- private key 只允许存在于本地 ignored `sparkle_private_key` 或显式 `SPARKLE_PRIVATE_KEY` 路径；禁止跟踪、打包、上传或写入输出。
- `release-check.sh` 验证 app bundle、嵌套 Sparkle framework、DMG、版本、固定下载 URL 和 `sparkle:edSignature`，任一缺失即停止发布。
- 当前产物只有 ad-hoc code signature，没有 Developer ID signing/notarization；安装文档必须显式说明 Gatekeeper 边界。

标准安全检查由 `scripts/policy-scan.sh` 和 [QA matrix](../qa/00-verification.md) 定义。任何新增 AppKit/WebKit、execution surface、stdin、persistence、dependency 或 external update source 都必须同步测试和本策略。
