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
