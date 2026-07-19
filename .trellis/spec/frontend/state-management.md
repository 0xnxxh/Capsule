# State Management

## Scenario: Active-scene Host refresh and snapshot freshness projection

### 1. Scope / Trigger

- Trigger: scene activation changes, Vault lock state changes, Host deletion, manual refresh, or snapshot age changes.

### 2. Signatures

- `AppModel.handleScenePhase(_:)` / `updateBackgroundRefresh()` / `stopBackgroundRefresh()`
- `HostRefreshCoordinator.refreshAll(hostIDs:trigger:)`
- `SnapshotFreshness(snapshot:now:staleInterval:)`
- `HostHealth(snapshot:now:)`

### 3. Contracts

- Background refresh runs only while the scene is active, the Vault is unlocked, and startup metadata is writable.
- One scheduler owns one immediate round followed by a non-overlapping 5-minute cadence. Production refresh concurrency is 8; one Host may have at most one reservation/job.
- Scene inactive/background, Vault lock, Host deletion, metadata/Vault restore, and model shutdown cancel queued/running work and wait for cleanup.
- Manual trust and unsaved-passphrase decisions remain user-interactive; background refresh never presents trust/passphrase UI.
- `sampledAt` is the last successful sample; `lastAttemptedAt` is the latest attempt; optional `restoredAt` marks backup provenance. Restored or future-dated samples are stale until a new probe success replaces them. A 10-minute interval otherwise projects `fresh`, `stale`, `lastKnown`, `unavailable`, or `neverRefreshed`.
- Lists must replace historical metric cells with `STALE`/`LAST-KNOWN`/`OFFLINE`; detail may show historical values only with an explicit banner and sample time.
- `lastKnownViewed` Audit is emitted when the user actually selects a Last-Known Host, not when the refresh fails.

### 4. Validation & Error Matrix

- active + unlocked -> start one scheduler; repeated start is ignored.
- inactive or locked -> cancel scheduler/coordinator and clear active indicators.
- age <= 600 seconds -> fresh; age > 600 -> stale.
- restored or future-dated successful sample -> stale, never fresh.
- successful sample + later failure -> Last-Known; failure without success -> unavailable.
- cancellation -> prior snapshot/failure unchanged.

### 5. Good/Base/Bad Cases

- Good: active unlocked app refreshes immediately, never overlaps rounds, and recomputes age each minute.
- Base: stale snapshot keeps sample time visible but is not rendered as current healthy data.
- Bad: every view computes its own freshness rules, or a failed refresh immediately records `lastKnownViewed`.

### 6. Tests Required

- Scheduler repeated-start/non-overlap/stop-waits tests.
- Coordinator production cap/duplicate/single and batch cancellation/no late write tests.
- Injected-date freshness boundary, future date, restored provenance, Last-Known/unavailable, persistence round-trip, and failure-preservation tests.

### 7. Wrong vs Correct

#### Wrong

```swift
let healthy = snapshot.failure == nil
Text(snapshot.cpuPercent) // historical value presented as live
```

#### Correct

```swift
let freshness = SnapshotFreshness(snapshot: snapshot, now: now)
guard freshness.state == .fresh else { return freshness.label }
```

## Scenario: Foreground one-shot Remote Command state

### 1. Scope / Trigger

- Trigger: Host command preview, confirmation, execute/cancel, trust/passphrase resume, Vault lock, Host mutation, restore, or model shutdown.

### 2. Signatures

- `AppModel.submitRemoteCommand(_:confirmation:)`
- `AppModel.executeRemoteCommand(_:unsavedPassphrase:)`
- `AppModel.cancelRemoteCommand(for:)` / `cancelAllRemoteCommands()`
- `RemoteCommandView` / `RemoteCommandPreviewSheet` / `RemoteCommandResultView`

### 3. Contracts

- Form and secret values remain view-local. Building a request clears secret form values.
- A one-time passphrase handoff copies the current `@State` value into an immutable local value and clears the field synchronously before creating an async `Task`. The task must capture only that local copy; it must never read mutable view state after suspension.
- Preview retains one immutable `RemoteCommandExecutionRequest`; confirmation and trust/passphrase resume submit that exact value and request ID.
- `AppModel` permits one foreground command, retains only redacted display command plus structured terminal result in memory, and never creates Command History.
- The final review action generates primary confirmation. High-risk or production requests use the danger action and set elevated confirmation from the immutable request policy; no generic acknowledgement toggle is shown.
- Host edit/delete, Vault lock, metadata/Vault restore and model shutdown cancel and wait for SSH cleanup plus terminal Audit completion.
- Result UI separates stdout, stderr, exit, duration, exact failure category and terminal-Audit warning.

### 4. Validation & Error Matrix

- locked Vault -> `vaultLocked`, no request starts.
- incompatible environment or changed Host after preview -> blocked by coordinator.
- missing private-key passphrase -> passphrase sheet retains the same request, then retries once with unsaved bytes.
- first-use trust after an unsaved passphrase -> the accepted request ID remains unchanged; because trust state does not retain the secret, the app may explicitly request the passphrase again before the trusted retry.
- trust required/changed -> trust sheet retains the same request, then retries only after explicit acceptance.
- second foreground request -> visible wait/cancel message, no hidden queue.

### 5. Good/Base/Bad Cases

- Good: user previews redacted command, confirms, cancels an active command, and sees `cancellation` with empty active state.
- Base: Snippet library has no compatible entry and shows an explicit environment-bound empty state.
- Bad: re-rendering a Snippet after confirmation, persisting actual command in presentation state, or dismissing Vault lock before cancellation completes.
- Bad: starting `Task { use(passphrase) }` and then clearing `passphrase`; the task can observe the cleared `@State` value and turn a valid key into an authentication/parse failure.

### 6. Tests Required

- Core equality tests for preview/request/executor and risk confirmation.
- Coordinator tests for Host/environment revalidation, passphrase forwarding and cancel-waits-for-terminal-Audit.
- App-layer regression proving one-time secret handoff returns the pre-clear value and clears form state.
- Packaged UI E2E with controlled SSH for execute/cancel, trust resume, unsaved-passphrase resume, Snippet rendering, secret redaction and environment blocking.

### 7. Wrong vs Correct

#### Wrong

```swift
Button("Execute") {
    let rebuilt = renderer.render(currentFormValues)
    service.execute(rebuilt)
}
```

#### Correct

```swift
let request = RemoteCommandPreview(request: builtRequest).request
await model.submitRemoteCommand(request, confirmation: confirmation)
```

#### Wrong

```swift
Task { await connect(passphrase: passphrase) }
passphrase = ""
```

#### Correct

```swift
let submittedPassphrase = OneTimeSecretInput.take(&passphrase)
Task { await connect(passphrase: submittedPassphrase) }
```

## Gotcha: Actor-call creation is not actor-call admission

- Creating `Task { await actor.stop() }` does not prove `stop()` has entered the actor before the next statement runs.
- Async lifecycle tests must wait on an observable actor-owned state/continuation before releasing a gate that changes the outcome.
- A `Task.yield()` is not an admission barrier and can produce schedule-dependent false failures.

Wrong:

```swift
let stopping = Task { await scheduler.stop() }
await cleanup.release() // stop may not have entered the actor yet
```

Correct:

```swift
let stopping = Task { await scheduler.stop() }
while await scheduler.stopRequestCount() < expected { await Task.yield() }
await cleanup.release()
```

## Scenario: Local Runtime discovery, update plan and outcome projection

### 1. Scope / Trigger

- Trigger: Local Runtime selection, refresh, update check, confirmation,
  cancellation, Installer handoff or post-update verification.

### 2. Signatures

- `AppModel.LocalRuntimeDiscoveryState`
- `AppModel.LocalRuntimeUpdateState`
- `AppModel.refreshLocalRuntime()` / `startLocalRuntimePreparation()` /
  `startLocalRuntimeExecution(...)`
- `LocalRuntimeView`

### 3. Contracts

- Discovery, immutable update plan and final outcome are separate state values.
  Views never construct argv, metadata, version, receipt or service truth.
- Review renders source, current/target, asset/digest, permission, interruption,
  running count, expiry and verification plan from one Core plan.
- The single final danger action constructs all three plan-bound acknowledgement
  fields. AppModel/Core still validates confirmation and expiry before writing
  `runtimeUpdateConfirmed`; an absent field in any bypass path writes a blocked
  Audit and never reaches the manager.
- UI never projects installed success optimistically. Discovery is replaced
  only from a post-update observation carried by the Core outcome.
- Cancellation, partial, executed-unconfirmed and unknown have distinct text;
  cancellation never implies rollback.
- Packaged fixture mode requires explicit safe temporary paths. Invalid fixture
  configuration blocks startup rather than falling back to production updater.

### 4. Validation & Error Matrix

- missing acknowledgement → blocked state, zero handoff, no confirmed Audit.
- audit persistence before execution → block execution.
- post-outcome audit failure → retain observed outcome plus visible warning.
- fixture path outside temporary root → startup blocker, no production fallback.

### 5. Good/Base/Bad Cases

- Good: typed discovery → review → exact confirmation → truthful outcome.
- Base: current/unsupported/unknown shows explicit no-plan state.
- Bad: one mutable boolean drives discovery, execution and success, or the view
  rewrites Core failures into optimistic installed state.

### 6. Tests Required

- AppModel state separation, exact plan confirmation, audit order and cancel.
- Packaged visible UI fixture with CLI/receipt/service parity and cleanup.

### 7. Wrong vs Correct

#### Wrong

```swift
isInstalled = true // immediately after opening Installer
```

#### Correct

```swift
localRuntimeUpdate = .finished(plan, outcome)
projectDiscovery(from: outcome) // only if Core supplied an observation
```

## Scenario: Local Runtime resources, registry secret, history and diagnostics state

### 1. Scope / Trigger

- Trigger: Local Runtime volume/network/registry actions, resource refresh/detail,
  saved presets, redacted history, diagnostics export, cancellation or app termination.

### 2. Signatures

- `AppModel.refreshLocalRuntime()` / `selectLocalRuntimeVolume(_:)` /
  `selectLocalRuntimeNetwork(_:)`
- `AppModel.prepareLocalRuntimeRegistryLogin(...)` /
  `startLocalRuntimeActionExecution(..., registrySecret:)`
- `AppModel.cancelLocalRuntimeResources()` / `prepareForTermination()`
- `MetadataStore.appendLocalRuntimeHistory(_:)` /
  `updateLocalRuntimePreferences(_:)`
- `LocalRuntimeDiagnostics.preview()` / `export(...)`

### 3. Contracts

- `LocalRuntimeFeatureState` has one Local Runtime resource/action presentation owner. Views consume typed
  inventory, detail, immutable plan, outcome, dashboard and metadata projections;
  they never parse CLI JSON or construct argv.
- The registry secret stays in a `SecureField`. The action copies it with
  `OneTimeSecretInput.take`, clears the field synchronously, constructs one
  `OneShotRegistrySecret`, and only then creates the async task. No AppModel state
  stores the string value.
- Resource refresh/detail tasks are cancellation-aware and compare request/resource
  identity before publishing. Late results after selection change or cancel are ignored.
- Dashboard is a projection of current CLI inventory, including availability,
  current/last-known counts, issues, sampled time, CLI version and capability schema;
  it is never persisted as runtime truth.
- Metadata format 2 persists only bounded typed history, typed presets and retention
  preferences through staged validation and atomic replacement. Audit remains separate.
- Diagnostics previews its allowlisted sections and excluded categories, then exports
  only summarized runtime counts/state plus redacted history fields to an explicit
  destination using atomic replacement.
- `prepareForTermination()` waits for resource/action/log/update cancellation; menu
  cancel and scene shutdown cannot permit late UI or history writes.

### 4. Validation & Error Matrix

- empty registry secret -> execute disabled; reused one-shot -> `requestStale`.
- unavailable/partial/stale/last-known/unknown domain -> explicit presentation state,
  never rendered as current empty success.
- plan/confirmation/resource identity drift -> blocked result; no optimistic snapshot.
- invalid preset or duplicate normalized name -> metadata error, old state unchanged.
- history over retention limit -> oldest entries removed in the same atomic update.
- invalid diagnostics destination/write failure -> no partial destination artifact.
- cancel/selection change/termination -> task cleanup completes before state teardown;
  late result does not overwrite the winner.

### 5. Good/Base/Bad Cases

- Good: a registry secret is copied then cleared, the exact plan executes, fresh CLI
  truth refreshes the dashboard, and only a typed redacted history entry is persisted.
- Base: a stopped service preserves last-known per-domain state with explicit labels.
- Bad: a task reads `@State` after clearing it, a view stores raw inspect JSON in
  history, or a successful process exit directly mutates dashboard counts.

### 6. Tests Required

- AppModel: all snapshot availability states, exact plan/confirmation, drift, cancel,
  late-result suppression, typed history ordering, retention/clear and diagnostics.
- UI policy: accessibility identifiers, keyboard/menu commands, secure field clearing,
  disabled unsupported states and constrained Finder/Terminal handoff.
- Packaged smoke: CLI identity/service/resource/dashboard parity and unchanged real
  runtime state after exit.

### 7. Wrong vs Correct

#### Wrong

```swift
Task { await model.login(secret: registrySecret) }
registrySecret = ""
```

#### Correct

```swift
let submitted = OneTimeSecretInput.take(&registrySecret)
let secret = try OneShotRegistrySecret(submitted)
Task { await model.execute(plan, registrySecret: secret) }
```

## Scenario: Offline terminal emulation and paste safety

### 1. Scope / Trigger

- Trigger: one foreground SSH PTY session renders output, accepts keyboard input, resizes, receives paste, or reaches the scrollback boundary.

### 2. Signatures

- `TerminalEmulatorAdapter.load()` / `write(_:token:)` / `resize(columns:rows:)` / `dispose()`
- `TerminalBridgeMessageDecoder.decode(_:expectedSessionID:)`
- `TerminalOutputGate.begin(token:)` / `acknowledge(token:)`
- `TerminalPasteSafetyPolicy.evaluate(_:)` / `confirm(_:)` / `cancel(_:)`

### 3. Contracts

- The approved xterm.js 6.0.0 JavaScript, CSS, license, manifest, page and bridge are copied into the app resource bundle; startup verifies fixed metadata and SHA-256 checksums before loading.
- `WKWebView` uses a non-persistent data store, local-file-only initial navigation, strict CSP, disabled inspection and no external navigation or new windows.
- Native output is passed as a parameter to a fixed JavaScript function. One output chunk remains pending until xterm's write callback returns the exact string token; no second unacknowledged chunk is admitted.
- Bridge messages use an exact key schema, the active session ID, bounded base64 payloads and exact integer resize values. Unknown keys, types, sessions or oversized messages fail explicitly.
- Scrollback is fixed at 5,000 rows. Eviction sets a sticky runtime-only truncation flag; transcript bytes are never exported or persisted.
- Capture-phase paste prevents browser insertion. Plain single-line UTF-8 can proceed; multiline, control, ESC or NUL paste requires native confirmation. Confirm returns the exact bytes without appending Enter; cancel returns no bytes.
- Remote output cannot open links/windows, navigate, access clipboard, emit notifications, make network requests or forward logs. OSC 52, 777 and 1337 are consumed without local side effects.

### 4. Validation & Error Matrix

- missing or changed resource -> `terminalResourceMissing` / `terminalResourceIntegrityFailed`.
- malformed bridge message -> `invalidTerminalBridgeMessage`.
- second pending output chunk -> `terminalEmulatorBusy`.
- oversized output or bridge payload -> `terminalEmulatorChunkTooLarge`.
- invalid UTF-8 or paste above 64 KiB -> `invalidTerminalPasteEncoding` / `terminalPasteTooLarge`.
- parser/page failure -> `terminalEmulatorFailed`; SSH lifecycle owns cleanup.

### 5. Good/Base/Bad Cases

- Good: split UTF-8 and ANSI sequences render in order, each chunk is acknowledged, and a risky paste is shown for confirmation before exact-byte send.
- Base: more than 5,000 lines evicts old rows and exposes a visible sticky truncation state without transcript retention.
- Bad: interpolating terminal bytes into JavaScript source, allowing a second pending chunk, or letting WebKit/xterm handle paste directly.

### 6. Tests Required

- Resource version/license/checksum and packaged-resource verification.
- Exact bridge schema, wrong-session, oversized-payload and one-chunk gate tests.
- WebKit split UTF-8/control, slow parser, scrollback truncation, paste capture, navigation and OSC side-effect tests.
- Pure paste summary, confirmation, cancel, exact bytes and no-auto-Enter tests.
- Source-policy and git-diff secret scans proving no transcript/input/output persistence or logging path.

### 7. Wrong vs Correct

#### Wrong

```swift
webView.evaluateJavaScript("terminal.write('\\(untrustedText)')")
service.acknowledgeOutput(token) // before xterm parsing completes
```

#### Correct

```swift
try await webView.callAsyncJavaScript(fixedSource, arguments: ["base64": data.base64EncodedString()])
try await outputGate.acknowledge(token: parsedToken)
```

## Scenario: One foreground Interactive SSH Terminal owner

### 1. Scope / Trigger

- Trigger: opening Terminal from Host detail, trust/passphrase resume, Terminal close/reconnect, Host selection or mutation, Vault lock, restore, or application termination.

### 2. Signatures

- `AppModel.openTerminal(for:)` / `startTerminal(request:unsavedPassphrase:)`
- `AppModel.disconnectTerminal()` / `reconnectTerminal()` / `cancelTerminal()`
- `AppModel.prepareForTermination()`
- `TerminalPresentation` / `TerminalView`

### 3. Contracts

- `AppModel` owns one `TerminalPresentation` and one emulator adapter. Views never own credentials, rebuild requests, or keep terminal bytes after handing them to the adapter.
- Trust and missing-passphrase sheets retain the exact immutable request. A one-time passphrase is copied before the view clears its field. Trust state never retains that secret.
- `terminalSecurityPrompt` is explicit AppModel state presented by one sheet. Trust → passphrase changes the typed content while the sheet stays presented; do not derive two competing nested sheets from `pendingTrust` and `pendingPassphrase`.
- Disconnect closes the current request. Reconnect is user-triggered only after a terminal outcome and creates a new request ID from the same selected Host snapshot, promoting the last live terminal size into the new request's immutable initial size.
- Host selection, edit/delete, Vault lock, metadata/Vault restore, and application termination await coordinator cancellation, terminal Audit, SSH resource cleanup, event forwarding termination, and emulator disposal before the mutation or process exit continues.
- `CommandGroup(replacing: .appTermination)` routes the normal Quit command through `prepareForTermination()`; the AppKit delegate remains the fallback for external termination requests.
- Open in Terminal constructs an `ssh:` URL with `URLComponents`, passes no Vault value or shell string, and displays the independent trust/credential warning before handoff.

### 4. Validation & Error Matrix

- no selected Host or locked Vault -> no hidden session starts; show the existing structured error/sheet.
- second open while a terminal exists -> retain the current foreground owner; do not queue another session.
- Host/reference drift before resume -> coordinator rejects the request and requires a new session.
- trust required -> same request enters trust presentation; acceptance retries that request.
- missing protected-key passphrase -> same request enters passphrase presentation; submission retries that request with runtime-only bytes.
- terminal Audit failure -> preserve the real terminal outcome and display an Audit warning.
- transport/start failure -> preserve the typed SSH failure without also reporting an emulator failure; dispose WebKit and keep the structured outcome visible.
- adapter/parser failure -> fail the SSH request explicitly, dispose WebKit, and await cleanup. Disposal is idempotent and must not emit a late emulator failure.

### 5. Good/Base/Bad Cases

- Good: Trust acceptance and one-time passphrase both retry one request; an explicit reconnect later has a different ID.
- Base: local Disconnect shows a structured local-close outcome, then allows Reconnect.
- Bad: dismissing the terminal sheet before `cancelTerminal()` finishes, regenerating the request after Trust, or relying only on `applicationWillTerminate` for async cleanup.
- Bad: attaching separate Trust and passphrase `.sheet` modifiers inside the Terminal sheet; SwiftUI can drop the first presentation or the immediate Trust → passphrase transition.

### 6. Tests Required

- AppModel tests for same-request Trust/passphrase resume, Trust → second-passphrase transition, and Host selection waiting for terminal Audit cleanup.
- Presentation tests for bounded escaped paste preview, structured outcome, and parameterized secret-free handoff.
- Packaged app loopback evidence for Host-to-Terminal, Trust, input/output, Disconnect/Reconnect, warning UI, and Quit cleanup.
- Shared protected-key real-SSH evidence plus AppModel resume tests for the passphrase path.

### 7. Wrong vs Correct

#### Wrong

```swift
pendingTrust = .terminal(TerminalRequestFactory.make(host))
NSApp.terminate(nil) // async cleanup has not run
```

#### Correct

```swift
pendingTrust = .terminal(existingRequest)
await model.prepareForTermination()
NSApp.terminate(nil)
```

## Scenario: Remote Docker mutation preview, confirmation and result state

### 1. Scope / Trigger

- Trigger: a user selects a container, image, prune, or Compose action in the selected Host Docker workspace.

### 2. Signatures

- `AppModel.prepareRemoteDockerMutation(_:hostID:)`
- `AppModel.prepareRemoteDockerMutation(intent:unsavedPassphrase:)`
- `AppModel.executeRemoteDockerMutation(plan:elevatedConfirmed:)`
- `AppModel.executeRemoteDockerMutation(execution:unsavedPassphrase:)`
- `RemoteDockerPresentation.Mutation`: idle, preparing, reviewing, executing, finished, failed.

### 3. Contracts

- View-local forms produce `RemoteDockerMutationAction` values only. Exec arguments are one argv value per line; Compose services are a typed list. No UI state contains a rendered mutation command.
- The Host name, username/address/port, environment and Host ID remain visible through review and result. Review shows targets, IDs, states, affected count, dependencies, force/remove/recreate flags, irreversibility, data-loss risk and recovery guidance.
- AppModel retains the exact intent for preparation trust/passphrase resume and the exact plan/confirmation pair for execution resume. It never rebuilds either from mutable form state.
- Standard/elevated plans use the final review button as explicit confirmation. `irreversible || dataLossRisk` additionally requires exact target identity input; missing impact identity fails closed. `stateDrift` invalidates the old review and execution is blocked.
- Result presentation separates remote exit/output/duration from post-action verification. Unknown and executed-unconfirmed outcomes remain visible; cancellation does not discard them.
- Rejecting trust or cancelling passphrase clears the pending mutation view. Host selection/edit/delete, Vault lock, restore and shutdown cancel/wait before cross-Host publication.
- Output is bounded by Core policy, memory-only and never written to history, Audit details or logs.

### 4. Validation & Error Matrix

- Locked Vault or stale Host -> visible failure; no operation starts.
- Second foreground Docker operation -> visible wait/cancel message; no hidden queue.
- Missing passphrase/trust -> pending state keeps the same intent or plan/confirmation.
- Irreversible target proof missing/mismatched -> execute disabled. Missing elevated Core confirmation in a bypass path still returns `confirmationRequired`.
- Drift -> failed review message; prepare again.
- Cancellation after possible dispatch -> `outcomeUnknown`, optional refreshed truth and explicit no-rollback warning.

### 5. Good/Base/Bad Cases

- Good: review and execute use one immutable plan and result displays fresh same-Host CLI truth.
- Base: command returned but refresh failed; the UI distinguishes execution from unconfirmed current truth.
- Bad: rebuilding on Trust acceptance, showing only a green exit code, hiding Host identity, or offering interactive exec in the bounded Remote Command UI.

### 6. Tests Required

- AppModel: prepare/review/execute, trust and one-time passphrase resume, exact IDs, Host binding, verified refresh, unknown outcome and cancellation cleanup.
- Controlled SSH App integration: start/stop through AppModel and compare presentation snapshot/result with direct CLI for the same container and Host.
- Source policy: Docker mutation literals occur only in `RemoteDockerMutationAdapter.swift`; retain Docker TCP/sudo/socket/group and secret scans.

### 7. Wrong vs Correct

#### Wrong

```swift
Button("Confirm") {
    Task { await model.prepareRemoteDockerMutation(currentForm.action) }
}
```

#### Correct

```swift
Button("Confirm") {
    Task {
        await model.executeRemoteDockerMutation(
            plan: reviewedPlan,
            elevatedConfirmed: reviewedPlan.impact.risk == .elevated
        )
    }
}
```

## Scenario: Property-level UI observation, retained refresh, and stream publication

### 1. Scope / Trigger

- Trigger: adding App presentation state, refreshing Local Runtime truth, or publishing high-frequency Local Runtime stream events.

### 2. Signatures

- `@MainActor @Observable final class AppModel`
- focused `@MainActor @Observable` Workspace/Host/Security/Command/Terminal/
  Docker/Local Runtime/Streaming presentation owners
- `@State private var model: AppModel` at the application owner
- `@Bindable` focused owners in feature roots; `AppModel` remains the action facade
- `LocalRuntimeDiscoveryState.loading(previous:)`
- `LocalRuntimeResourceState.refreshing(previous:)`
- `StreamPresentationCoalescer.append(_:)` / `flushNow()` / `cancel()`

### 3. Contracts

- Mutable App presentation state belongs to a focused feature owner. AppModel
  forwarding accessors preserve the action facade and compatibility; feature
  roots bind focused owners directly. Do not add `@Published` or restore
  `@ObservedObject var model: AppModel`.
- Refresh publishes discovery/resource retained states before the first suspension. Previous truth keeps its original `sampledAt`; mutation remains disabled until `.loaded` replacement.
- Refresh success atomically replaces retained truth. Failure publishes `.failed(lastKnown:failure:)`; cancellation/late work cannot overwrite the winner.
- Local Runtime stream presentation batches typed events at `75ms`. Completion calls `flushNow()` once before outcome publication. Cancel/deinit calls `cancel()` and drops pending events.
- `CAPSULE_PERF_DIAGNOSTICS=1` is opt-in and logs only fixed surface/interaction names and numeric latency; user/runtime strings are forbidden.

### 4. Validation & Error Matrix

- initial refresh without previous truth -> compact initial loading state.
- refresh with previous truth -> retained rows/details plus scoped indicator; mutation disabled.
- refresh failure -> explicit Last-Known/failure with prior sample time.
- stream burst -> at most one publication per cadence; output remains bounded by existing App projection/Core policy.
- cancel, replaced request ID, or dismissed presentation -> pending batch dropped; late event ignored.
- performance diagnostics absent or not exactly `1` -> no diagnostics logging.

### 5. Good/Base/Bad Cases

- Good: Streaming owner changes do not invalidate Workspace tracking, one
  resource change invalidates its readers, 100 chunks publish as one batch, and
  refresh preserves selected content.
- Base: first load has no previous truth and shows a compact scoped progress state.
- Bad: `@Published var localRuntimeLogs`, per-chunk AppModel mutation, blanking inventory during refresh, or logging target/output in diagnostics.

### 6. Tests Required

- Source policy asserts focused owners, `@Observable`, no `@Published`, and no
  AppModel `@ObservedObject` consumers. Observation tracking proves cross-owner
  invalidation isolation.
- State tests assert retained truth before replacement, failure Last-Known, cancellation, and late-result suppression.
- Coalescer tests assert burst batching, sticky truncation, final flush, cancel/drop, and owned cleanup.
- Packaged fixture records 20 click-to-feedback samples, p50/p95, and feature/workspace body counts without sensitive fields.

### 7. Wrong vs Correct

#### Wrong

```swift
@Published var resources: Inventory?
resources = nil
for await chunk in stream { output += chunk.text }
```

#### Correct

```swift
@Observable final class LocalRuntimeFeatureState { var resources: ResourceState = .idle }
localRuntimeState.resources = .refreshing(previous: localRuntimeState.resources.inventory)
coalescer.append(event)
```

> How state is managed in this project.

---

## Overview

<!--
Document your project's state management conventions here.

Questions to answer:
- What state management solution do you use?
- How is local vs global state decided?
- How do you handle server state?
- What are the patterns for derived state?
-->

(To be filled by the team)

---

## State Categories

<!-- Local state, global state, server state, URL state -->

(To be filled by the team)

---

## When to Use Global State

<!-- Criteria for promoting state to global -->

(To be filled by the team)

---

## Server State

<!-- How server data is cached and synchronized -->

(To be filled by the team)

---

## Common Mistakes

<!-- State management mistakes your team has made -->

(To be filled by the team)
