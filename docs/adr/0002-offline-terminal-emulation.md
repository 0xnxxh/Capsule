# ADR 0002: Offline Terminal Emulation Boundary

日期：2026-07-11
状态：Accepted

## 背景

Gate 2 必须在 Capsule 内实现交互式 SSH PTY Terminal，并正确处理 UTF-8 分片、ANSI/control sequences、resize、bounded scrollback 和 large-output backpressure。目标明确禁止自研残缺 ANSI parser；因此需要成熟 terminal emulator。

候选必须同时满足：受维护、许可证可接受、macOS 15+/Swift 6 构建可用、分发体积可控、远端 output 不能触发本地 secret/文件/clipboard/navigation/notification/process/network 副作用。

## 决策

Gate 2 固定引入 `@xterm/xterm` 6.0.0 的离线 runtime assets：

- 只把 `lib/xterm.js`、`css/xterm.css` 和 MIT license 作为 app resources 复制入仓库与 bundle。
- 不引入 npm runtime、Node.js、CDN、远程 fetch、source maps、TypeScript sources、tests 或 post-install script。
- assets 记录版本、来源 URL、SHA-256 和 license；package/release verification 校验 bundle 中的文件与 checksum。
- 使用 system `WKWebView` 承载本地页面，ephemeral data store、严格 CSP、拒绝所有 navigation/new-window/network、`isInspectable = false`、无 console/log bridge。
- xterm.js 设置 bounded scrollback；所有 output 通过固定函数参数传入 `Uint8Array`，禁止把 terminal bytes 拼接为 JavaScript source。
- 使用 `terminal.write(Uint8Array, callback)` 的 callback 作为 parser acknowledgement，驱动 NIOSSH manual-read backpressure。
- 注册 consume-only OSC 52/777/1337 handlers、拒绝所有 link activation，并保持 window manipulation disabled。
- capture phase 拦截 browser paste，在进入 xterm.js 默认 paste handler 前交给 native `TerminalPasteSafetyPolicy`；确认后精确发送原 bytes且不追加 Enter。

`Package.swift` 只声明/复制本地 resources；不得新增远程 Swift package dependency。用户已于 2026-07-11 批准本决策与 dependency/resource 变更。

## 影响

- 终端 emulation 由成熟且广泛使用的 xterm.js 负责，Capsule 不维护 ANSI parser。
- app bundle 增加约 497 KiB 的 runtime/CSS/license 资产，另有最小 local bridge HTML/JS。
- 新增 WebKit trust boundary；必须以 CSP、message schema、navigation cancellation、offline asset checksum 和 no-log policy 锁定。
- JS/WebKit 可能复制 terminal bytes；Capsule 能限制队列、scrollback、持久化和日志，但不能证明全进程内存零化。
- xterm.js 的 DOM paste 默认路径必须始终被 native capture 拦截；这是行为测试和 packaged UI E2E 的发布门。

## 备选方案

### SwiftTerm

不采用：

- MIT、活跃、原生 Swift；v1.13.0 为 2026-03-27 最新 release。
- v1.12/v1.13 的 SwiftPM target 包含 Metal shader；在 Capsule 当前 Xcode 27 环境中因未安装可选 Metal Toolchain而构建失败。为 Terminal 单独修改系统 Xcode component 属于不必要环境扩张。
- v1.10.1 不含 Metal resource，并已用 Swift 6.4 release build 验证通过；但它解析 Kitty graphics `f`/`t`/`s` transmissions。`f` 会解析并读取除 `/proc`、`/sys` 和大部分 `/dev` 外的本机可读路径，`s` 会读取 shared memory；公开 options 没有关闭该 parser path。
- 在 SwiftTerm 前过滤 APC/Kitty sequences 会要求 Capsule 实现并维护 partial control-sequence parser，违反 Gate 2 约束。

### Ghostty/libghostty

不采用：项目活跃且 MIT，但没有稳定 SwiftPM embeddable library surface；需要 Zig/native build、resource 和 packaging pipeline，超出单 Terminal MVP 的最小范围。

### 自研 ANSI parser 或 plain `TextEditor`

不采用：不能正确覆盖 terminal control semantics、alternate buffer、cursor、UTF-8 fragmentation、resize/reflow和安全边界，违反明确目标。

## 验证

- resource/version/license/SHA-256 verification。
- WebKit harness 证明无 network/navigation/new window/console persistence。
- OSC clipboard/notification/link/window sequences 不产生本地副作用。
- UTF-8/ANSI/control split 与 xterm.js parser acknowledgement tests。
- 5,000-row scrollback、visible truncation 与 bounded pending bytes tests。
- paste capture/summary/confirm/reject/exact-send/no-auto-Enter tests。
- packaged app、secret/transcript/log scan、package、codesign 和 isolated launch。
