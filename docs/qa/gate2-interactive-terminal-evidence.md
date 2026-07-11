# Gate 2 Interactive SSH Terminal Evidence

## Status

Verified on 2026-07-11. The user reviewed the final report and approved one Gate 2 feature commit plus parent/child Trellis archive; no push was requested or performed.

## Scope

- One selected-Host foreground SSH PTY Terminal owned by `AppModel`.
- Immutable `SSHTerminalSessionRequest`; Trust/passphrase resume reuses that value, while explicit Reconnect creates a new request ID.
- Explicit connection/PTTY/shell/active/closing/terminal state and typed outcome taxonomy.
- Single PTY byte stream with one-chunk parser acknowledgement, bounded input/output queues, resize coalescing, TCP keepalive and inactivity watchdog.
- Offline `@xterm/xterm` 6.0.0 resources in an ephemeral, navigation/network-denying `WKWebView` boundary.
- Native paste interception, summary and confirmation; exact bytes on confirm, zero bytes on cancel, no automatic Enter.
- Host detail Terminal entry, Host/address/request/status header, Disconnect/Reconnect, truncation/Audit warnings, structured outcome and parameterized Open in Terminal handoff.
- Privacy-safe start/terminal Audit with no terminal content, credential or passphrase fields.

Excluded: multi-tab/concurrent/background/persistent sessions, transcript/history/recording, silent reconnect, startup commands, SFTP/forwarding, Remote Docker/Compose and Gate 3+.

## Dependency decision

The user approved Accepted `docs/adr/0002-offline-terminal-emulation.md`. Capsule vendors only xterm.js 6.0.0 runtime JavaScript, CSS and MIT license, plus the local page/bridge/manifest. No npm runtime, CDN or new remote Swift package dependency was added.

Startup and packaging verify fixed SHA-256 values. Remote terminal bytes enter JavaScript only as fixed-function parameters; they are never interpolated into executable source. CSP, non-persistent storage, navigation cancellation, new-window denial, consume-only OSC handlers and exact message schemas isolate untrusted output.

## Automated evidence

| Check | Command | Result |
| --- | --- | --- |
| Clean build | `scripts/build.sh --clean` | PASS, final debug build completed in 104.98 s |
| Unit and App tests | `scripts/test.sh` | PASS, 154 Core tests with 16 controlled-fixture skips plus 21 App tests; 0 failures |
| Controlled real SSH | `scripts/test-integration.sh` | PASS, complete Gate 0/1/2 matrix and runtime secret isolation |
| Source/secret policy | `scripts/secret-scan.sh` | PASS |
| Release package | `scripts/package-app.sh` | PASS, final release build completed in 139.15 s and ad-hoc signed app created |
| Bundle metadata | `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| Signature | `codesign --verify --deep --strict build/Capsule.app` | PASS |
| Isolated launch | `scripts/launch.sh --verify` | PASS |

`node --check Sources/CapsuleApp/Resources/Terminal/terminal-bridge.js` and `git diff --check` also passed. The final packaged bundle contains exactly the approved terminal page, bridge, CSS, xterm.js, xterm.css, metadata and MIT license; every SHA-256 value matches `TerminalResourceCatalog`.

The passing automated matrix includes:

- Request/policy bounds, state-machine transitions, channel reply handling, single-session ownership, output acknowledgement, input queue, resize, timeout/cancel and zero-resource cleanup.
- Coordinator exact-request revalidation, start/terminal Audit behavior and cancel-waits-for-Audit.
- AppModel same-request Trust/passphrase resume and Host-selection wait for terminal Audit cleanup.
- Resource metadata/license/checksum, exact bridge schema, wrong-session/oversized message rejection and one-chunk output gate.
- Real WebKit UTF-8/control rendering, scrollback truncation, slow parser, paste capture, navigation denial, OSC side-effect denial and dispose-without-false-failure.
- Paste classification/summary, C0/C1/DEL/ESC/NUL handling, exact confirm, zero-send cancel and no-auto-Enter.

## Controlled OpenSSH evidence

`scripts/test-integration.sh` creates disposable Debian/OpenSSH fixtures through the local Apple `container` CLI and binds them only to loopback. It does not connect to or mutate a developer-owned server.

Passed Gate 2 cases:

- explicit PTY allocation and shell readiness before `active`;
- initial `43x132` and resized `37x101` dimensions observed through `stty size`;
- interactive input/output, split UTF-8, ANSI/control bytes, remote exit `7` and duration;
- first-use Trust and protected OpenSSH key with unsaved passphrase, resuming the same request ID;
- authentication failure and unavailable-port transport failure;
- blackhole connection/handshake timeout;
- large output with delayed parser acknowledgement and bounded backpressure;
- deterministic inactivity-watchdog failure and cleanup;
- `PermitTTY=no` PTY rejection without a false active session;
- active local cancellation and controlled transport/container deletion mapped as network disconnect;
- zero operation, transport, session, pending-read and pending-write counts after every terminal outcome;
- password/passphrase/private-key canaries absent from business state.

OpenSSH does not expose a stable configuration-only shell-request rejection fixture: `session_shell_req` reports failure only for parent-side setup failures such as `dup`/`fork`. Shell `ChannelFailure` is therefore covered with an EmbeddedChannel unit test; an immediate child exit is not misreported as shell startup rejection.

## Packaged UI evidence

The release app was exercised with an isolated `CAPSULE_DATA_DIR` and a disposable loopback OpenSSH Host. The flow verified:

- Vault and password Host creation, Host detail Terminal entry and first-use Trust sheet;
- unsaved protected-key flow through passphrase, first-use Trust, an explicit second passphrase prompt, same request ID and a visible roundtrip marker;
- active xterm surface and a typed command returning a visible roundtrip marker;
- multiline paste showing `55 bytes · 2 lines · 1 control bytes · ESC no · NUL no`, bounded escaped preview, Cancel with zero remote file side effect, and explicit Confirm before byte handoff;
- plain single-line paste preserving exact command bytes and requiring a separate Enter before the remote file appeared, proving no automatic Enter;
- Disconnect producing a structured local-close outcome without a false emulator failure;
- explicit Reconnect creating a different request ID;
- visible Open in Terminal independent-trust/credential warning; URL construction is separately unit tested and the external app was not opened;
- normal `Command-Q` routing through async Terminal cancellation before process exit;
- terminal start/completion Audit for shutdown with `local_cancel` and no terminal content.

The isolated `metadata.json` contained only allowlisted terminal fields: Host/session IDs, terminal type, initial size, duration, termination reason, optional remote exit status and stable failure code. The output marker, password and Vault master password had zero hits in metadata and the empty app log.

The final clean package run caught and fixed a presentation bug before delivery: separate nested Trust and passphrase `.sheet` modifiers could leave the terminal at `Awaiting trust` without displaying the Trust sheet. A failing AppModel security-prompt assertion was added, Terminal now routes both cases through one typed sheet, and the rebuilt signed app then passed first-use Trust, a visible roundtrip marker, Disconnect, new-ID Reconnect and Quit cleanup. Post-clean-build smokes rendered fresh roundtrip markers; the final Capsule-menu Quit completed with status `0` after allowlisted `local_cancel` Audit cleanup.

A second packaged run found the adjacent Trust-to-passphrase transition could likewise lose the second prompt. Terminal security presentation is now explicit state owned by `AppModel`; one sheet stays presented while its typed content changes. A regression test locks the transition, and the rebuilt app passed passphrase → Trust → second passphrase → Active using one immutable request ID.

Resize and scrollback truncation are locked by native/WebKit tests against the same bundled page/bridge. The packaged run additionally exercised the real clipboard capture, confirmation UI, Cancel zero-send and no-auto-Enter boundary against a disposable loopback Host.

## Security and lifecycle

- Terminal input/output/transcript/title/selection/clipboard content are absent from `MetadataDocument`, Audit details, logs and Command History.
- Start Audit persistence failure blocks connection. Terminal Audit failure preserves the actual SSH result and surfaces an Audit warning.
- Closing the Terminal, switching Host, Host edit/delete, Vault lock, metadata/Vault restore and application termination await SSH plus Audit cleanup.
- Open in Terminal uses `URLComponents`; no shell interpolation or Vault secret is passed.
- The normal Quit command runs `prepareForTermination()` before `NSApp.terminate`; the AppKit delegate handles external termination requests as a fallback.

## Residual risks

- Swift, WebKit, JavaScript and third-party libraries may copy runtime terminal or passphrase bytes in process memory. Capsule prevents persistence/logging and bounds owned queues/scrollback but cannot prove whole-process zeroization.
- TCP keepalive plus an inactivity watchdog is not a server-acknowledged OpenSSH keepalive request. The pinned NIOSSH API exposes no public generic global-request surface; Capsule does not inject shell heartbeat bytes or hidden exec requests.
- The real fixture is local loopback. It does not model WAN loss, server throttling, all shell startup environments or every SSH server implementation.
- A pre-Gate-2 binary does not recognize the new terminal Audit kinds and may reject newer metadata. Preserve a pre-Gate-2 metadata backup before binary rollback.

## Decision gate

Report the implementation, dependency, verification and risks. Do not stage, commit, archive or push until the user explicitly confirms.
