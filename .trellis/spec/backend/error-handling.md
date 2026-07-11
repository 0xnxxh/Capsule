# Error Handling

## Scenario: SSH timeout and cancellation

### 1. Scope / Trigger

- Trigger: any NIOSSH connect, authentication, or probe operation.

### 2. Signatures

- `SSHProbeService.probe(host:credential:unsavedPassphrase:knownHost:timeoutSeconds:)`
- `SSHProbeService.cancelAll()`

### 3. Contracts

- The caller must receive `operationTimedOut` or `operationCancelled` promptly.
- Capsule owns the TCP `Channel` and closes it on timeout/cancellation.
- A lock-protected race coordinator resumes the caller exactly once; it must not wait for an uncooperative third-party handshake future to unwind.
- Late worker completion is ignored and cannot replace the winning error.

### 4. Validation & Error Matrix

- Timer wins -> close channel, return `operationTimedOut`.
- parent `Task` cancellation wins -> close channel, return `operationCancelled`.
- host key missing/changed -> `trustRequired` / `hostKeyChanged`.
- authentication delegate exhaustion -> `authenticationFailed`.

### 5. Good/Base/Bad Cases

- Good: a one-second blackhole timeout returns in under three seconds.
- Base: a normal authenticated probe returns a parsed snapshot.
- Bad: a throwing task group waits for a blocked handshake child after the timeout child wins.

### 6. Tests Required

- Use a TCP blackhole and assert exact errors plus elapsed time under three seconds.
- Run real password/key/protected-key authentication after the race implementation changes.

### 7. Wrong vs Correct

#### Wrong

```swift
return try await withThrowingTaskGroup { group in /* blocked child delays exit */ }
```

#### Correct

```swift
return try await withCheckedThrowingContinuation { continuation in
    race.install(continuation)
    race.track([worker, timeout])
}
```

## Scenario: SSH probe validation, output, and refresh persistence

### 1. Scope / Trigger

- Trigger: any fixed Linux probe submitted through `SSHProbing` or persisted by `HostRefreshCoordinator`.

### 2. Signatures

- `SSHProbing.probe(host:credential:unsavedPassphrase:knownHost:timeoutSeconds:)`
- `SSHProbing.cancelAll()` / `SSHProbing.activity()`
- `HostRefreshCoordinator.refresh(hostID:trigger:unsavedPassphrase:)`

### 3. Contracts

- Validate Host connection fields, username controls/length, timeout `1...60`, known-host ownership, credential byte limits, and credential/passphrase compatibility before registering an operation or opening a channel.
- The remote command is compile-time fixed; stdout is capped at 16 KiB and parsed only from allowlisted keys.
- Success requires explicit remote exit status `0`; stderr, non-zero exit, missing exit status, channel failure, invalid output, timeout, and cancellation are distinct errors.
- Every success/failure/timeout/cancellation terminal path waits for transport and child session close completion before the public operation returns. `activity()` must then report zero active operations/channels.
- Exactly one result wins. Late worker/handler completion cannot replace timeout/cancellation.
- Probe terminal persistence checks task cancellation at the storage linearization point. Cancellation cannot write a late success/failure; if cancellation Audit persistence fails, return `storageWriteFailed` rather than hiding it.
- Persisted `ProbeFailure.code` values are explicit stable snake_case identifiers; never use `String(describing:)` because associated values can leak host keys and produce unstable codes.

### 4. Validation & Error Matrix

- invalid Host/port/username -> matching validation error before connect.
- username control/overlength, password > 4 KiB, private key > 1 MiB, or password + unsaved passphrase -> validation error before connect.
- invalid timeout -> `invalidProbeTimeout`; known-host Host mismatch -> `knownHostMismatch`.
- stderr -> `probeStandardError`; non-zero exit -> `probeRemoteExit(status)`.
- channel closes without exit status -> `probeMissingExitStatus`.
- output > 16 KiB -> `probeOutputTooLarge`; malformed/unknown/duplicate/control output -> `probeParseFailed`.
- timeout/cancel -> exact `operationTimedOut` / `operationCancelled`, zero tracked resources, and no late terminal persistence.
- failure persistence error -> `storageWriteFailed` with prior document preserved.

### 5. Good/Base/Bad Cases

- Good: exit `0`, bounded allowlisted output, parsed snapshot, zero activity after cleanup.
- Base: partial allowlisted metrics return a snapshot with field errors.
- Bad: treating handler removal as success without seeing exit `0`, or swallowing a metadata write failure.

### 6. Tests Required

- Unit: invalid inputs allocate no resources; control/size/passphrase mismatch, output limit/stderr/non-zero/missing-exit/parser cases map exactly.
- Coordinator: production concurrency cap, duplicate Host suppression, single/batch cancellation, no late write, persistence-failure propagation.
- Storage: cancelled tasks cannot commit probe success/failure; persisted failure codes contain no host-key material.
- Integration: password/key/protected key, trust change, auth failure, timeout/cancel; assert operation/transport/session counts are zero.

### 7. Wrong vs Correct

#### Wrong

```swift
func handlerRemoved(...) { complete(.success(output)) }
try? await store.saveProbeFailure(...)
```

#### Correct

```swift
let data = try accumulator.finish() // requires explicit exit 0
try await store.saveProbeFailure(...)
```

## Scenario: Bounded one-shot SSH Remote Command

### 1. Scope / Trigger

- Trigger: any `RemoteCommandService` one-shot SSH exec or a shared SSH lifecycle change used by probe and command execution.

### 2. Signatures

- `RemoteCommandExecutionRequest.init(host:command:displayCommand:timeoutSeconds:outputPolicy:riskLevel:allowedEnvironments:source:operationSummary:requiresElevatedConfirmation:)`
- `RemoteCommandService.execute(request:credential:unsavedPassphrase:knownHost:)`
- `RemoteCommandService.cancel(requestID:)` / `cancelAll()` / `activity()`
- `SSHConnectionRuntime.makeAuthentication(...)` / `connect(...)` / `map(...)`

### 3. Contracts

- Preview and execution consume the same immutable request value. The request binds the Host value, actual/display command, timeout, output policy, risk, environment restriction and source; it is not `Codable`.
- Validate Host, known-host ownership, credential/passphrase, command `1...16 KiB`, command control characters, timeout `1...900`, allowed environment and output limits before registering an operation.
- Capture stdout and stderr separately. Default limits are 1 MiB per stream and 2 MiB combined; configured limits are at most 8 MiB per stream and 16 MiB combined.
- Do not use Citadel `executeCommandPair`: its current streams use unbounded buffering. Consume NIOSSH frames directly into bounded accumulators.
- Success requires an explicit exit status `0`. A non-zero exit is an error carrying the structured stdout/stderr/status/duration result.
- Active operation state owns both the `SSHConnectionBox` and the exactly-once race. Targeted cancel must close resources and resolve that race; removing the channel alone does not cancel the caller.
- Cancellation starts child-session and transport close concurrently, then awaits both. Waiting for child close before starting transport close can block until a remote descendant releases its output descriptors.
- Every terminal state returns only after cleanup; activity then reports zero operations, transport channels and session channels. Late worker/handler completion cannot replace timeout/cancel.
- Coordinator targeted/all cancellation also waits until the owning `execute` call finishes terminal Audit persistence. Vault lock, Host mutation, restore and shutdown must not race a late Audit write.

### 4. Validation & Error Matrix

- empty/oversized/control command -> `invalidRemoteCommand` before resource registration.
- timeout outside `1...900` -> `invalidRemoteCommandTimeout`.
- invalid stream/combined limit -> `invalidRemoteCommandOutputPolicy`.
- Host environment outside immutable allowlist -> `remoteCommandEnvironmentBlocked`.
- TCP/handshake/trust/auth failure -> existing explicit SSH error.
- stdout/stderr/combined overflow -> `remoteCommandOutputLimitExceeded(stream)` and immediate session/transport cleanup.
- invalid UTF-8 -> `remoteCommandInvalidEncoding(stream)`.
- no exit status -> `remoteCommandMissingExitStatus`.
- non-zero -> `remoteCommandRemoteExit(result)` with both streams, status and duration.
- timer/targeted cancel/parent cancellation -> exact `operationTimedOut` / `operationCancelled` in under three seconds for controlled blackhole/sleep fixtures.

### 5. Good/Base/Bad Cases

- Good: a command writes both streams, exits `0`, returns structured data, and activity is zero.
- Base: a command exits non-zero and the UI can still show its captured stdout/stderr/status/duration.
- Bad: `cancel(requestID:)` closes/removes a channel but never resolves the execution race, allowing a later remote exit to appear successful.
- Bad: cancellation awaits child close before starting transport close, so `sleep 30` or an APT hook delays cancel for 30 seconds.

### 6. Tests Required

- Unit: immutable preview equality; command/timeout/environment/policy validation; separate streams; missing/duplicate exit; independent/combined limits; per-stream UTF-8; immediate cancellation allocates no resources.
- Controlled SSH: trust/auth/transport failure, both streams, non-zero result, invalid encoding, large output, blackhole timeout and active `sleep` cancellation; assert zero resources after every terminal state.
- Controlled APT: actual `apt update` success, non-zero using an invalid local source, and active cancellation using an APT pre-invoke sleep. No developer server, sudo fallback or mock apt binary.
- Coordinator: start Audit failure blocks the executor; terminal Audit failure preserves the remote outcome; cancel waits until terminal Audit completes.
- Regression: all Gate 0 authentication, timeout/cancel and changed-host tests after any shared runtime or fixture change.

### 7. Wrong vs Correct

#### Wrong

```swift
await connection.cancelAndWait(.user)
activeConnections.removeValue(forKey: requestID)
// The execution continuation is still pending.
```

```swift
try? await session.close().get()
try? await transport.close().get() // Starts too late.
```

#### Correct

```swift
let operation = operations[requestID]
await operation.connection.cancelAndWait(.user)
operation.race.resolve(.failure(CapsuleError.operationCancelled))
```

```swift
let sessionClose = session.map(closeFuture)
let transportClose = transport.map(closeFuture)
try? await sessionClose?.get()
try? await transportClose?.get()
```

## Scenario: Bounded interactive SSH PTY lifecycle

### 1. Scope / Trigger

- Trigger: any `SSHTerminalService` request, PTY stream, resize, watchdog, or shared SSH connection cleanup change.

### 2. Signatures

- `SSHTerminalService.start(request:credential:unsavedPassphrase:knownHost:)`
- `SSHTerminalService.acknowledgeOutput(requestID:token:)`
- `SSHTerminalService.sendInput(requestID:bytes:)`
- `SSHTerminalService.resize(requestID:size:)`
- `SSHTerminalService.close(requestID:)` / `cancel(requestID:)` / `cancelAll()` / `activity()`
- Controlled integration env: `CAPSULE_SSH_BLACKHOLE_PORT`, `CAPSULE_SSH_REJECTED_PTY_PORT`, `CAPSULE_SSH_CONTAINER_NAME`.

### 3. Contracts

- `SSHTerminalSessionRequest` is immutable and binds Host value, credential reference, terminal type, initial character size, UTF-8, keepalive, stream policy, timeout and request ID. Reconnect creates a new request ID.
- Only one foreground operation may exist. PTY and shell requests require explicit `ChannelSuccessEvent` before the state becomes `active`.
- PTY data is one byte stream. At most one chunk is unacknowledged, and `autoRead = false` prevents another transport read until the exact token is acknowledged.
- NIOSSH uses `SSHClientConfiguration.maximumPacketSize` for both transport parsing and the child receive window. Keep the validated 128 KiB value; `maximumPendingInboundBytes` must be at least 128 KiB. Do not lower the transport parser limit to a desired UI chunk size.
- A connection timeout covers TCP plus SSH handshake/authentication. The active-session inactivity watchdog starts only after PTY and shell acknowledgement.
- Resize before `active` replaces the pending post-activation size without mutating the immutable initial size. Active resizes coalesce for 75 ms.
- Active transport errors and channel close without remote exit are `networkDisconnected`; establishment errors retain trust/authentication/transport/PTY/shell taxonomy.
- Child and transport close futures start concurrently. Terminal outcome is published only after timers, pending I/O and both channels are cleaned up, so `activity()` is zero when the outcome is visible.
- Terminal bytes are runtime-only and must not be logged, persisted, audited as content, or written to Command History.

### 4. Validation & Error Matrix

- invalid Host/type/size/timeout/keepalive/stream policy -> matching validation error before operation registration.
- duplicate request ID -> `terminalDuplicateSessionRequest`; second session -> `terminalSessionAlreadyActive`.
- PTY reply failure -> `terminalPTYAllocationFailed`; shell reply failure -> `terminalShellStartupFailed`; neither may publish `active`.
- wrong output token -> `invalidTerminalOutputAcknowledgement` without releasing bytes.
- input or queued-byte overflow -> `terminalInputTooLarge` / `terminalInputQueueExceeded`.
- pending inbound/event overflow -> `terminalStreamBackpressure` / `terminalEventStreamOverflow` and immediate cleanup.
- resize send failure -> `terminalResizeFailed`; inactivity expiry -> `terminalKeepaliveTimedOut`.
- remote exit -> completed result with optional exit status; active transport loss -> failed `networkDisconnected`; local close/cancel -> completed local reason after cleanup.
- cleanup failure overrides a nominal terminal result with `terminalCleanupFailed`.

### 5. Good/Base/Bad Cases

- Good: a PTY preserves split UTF-8/control bytes, propagates `stty size`, drains acknowledged output, reports exit `7`, and exposes zero resources.
- Base: a local close before handshake finishes cancels the worker and reports `localClose` with zero resources.
- Bad: mapping `errorCaught` on an active PTY directly to generic transport failure before `channelInactive`; this loses the distinct network-disconnect outcome and may discard buffered bytes.
- Bad: setting NIOSSH `maximumPacketSize` to 32 KiB to match an application chunk limit; the same value also bounds encrypted SSH packet parsing.

### 6. Tests Required

- Unit: immutable request/policy bounds, state transitions, explicit PTY/shell replies, one-chunk acknowledgement, active error draining, input/resize/timeout/cancel and zero activity.
- Controlled OpenSSH: PTY shell, exact initial/changed size, UTF-8/control bytes, large output with delayed first acknowledgement, blackhole timeout, inactivity watchdog, `PermitTTY=no`, active cancellation and controlled container deletion.
- OpenSSH shell request rejection is not a stable configuration fixture: `session_shell_req` returns failure only when parent-side `dup`/`fork` setup fails. Keep shell `ChannelFailure` coverage at EmbeddedChannel level; do not claim an invalid login shell or immediate child exit is a shell-request rejection.
- Regression: all Gate 0 probe and Gate 1 Remote Command integration cases after shared `SSHConnectionRuntime` or `SSHConnectionBox` changes.

### 7. Wrong vs Correct

#### Wrong

```swift
func errorCaught(context: ChannelHandlerContext, error: Error) {
    complete(.failure(error))
}
```

```swift
configuration.maximumPacketSize = policy.maximumInboundChunkBytes
```

#### Correct

```swift
if readingStarted {
    remoteClosed = true
    finishRemoteCloseIfDrained()
} else {
    fail(error, context: context)
}
```

```swift
configuration.maximumPacketSize = 128 * 1_024
```

> How errors are handled in this project.

---

## Overview

<!--
Document your project's error handling conventions here.

Questions to answer:
- What error types do you define?
- How are errors propagated?
- How are errors logged?
- How are errors returned to clients?
-->

(To be filled by the team)

---

## Error Types

<!-- Custom error classes/types -->

(To be filled by the team)

---

## Error Handling Patterns

<!-- Try-catch patterns, error propagation -->

(To be filled by the team)

---

## API Error Responses

<!-- Standard error response format -->

(To be filled by the team)

---

## Common Mistakes

<!-- Error handling mistakes your team has made -->

(To be filled by the team)
