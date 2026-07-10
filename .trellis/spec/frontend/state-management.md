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
- Every command requires primary confirmation; high risk or production additionally requires elevated confirmation.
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
