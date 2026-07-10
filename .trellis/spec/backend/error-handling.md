# Error Handling

## Scenario: SSH timeout and cancellation

### 1. Scope / Trigger

- Trigger: any NIOSSH connect, authentication, or probe operation.

### 2. Signatures

- `SSHProbeService.probe(host:credential:unsavedPassphrase:knownHost:timeoutSeconds:)`
- `SSHProbeService.cancelAll()`

### 3. Contracts

- The caller must receive `operationTimedOut` or `operationCancelled` promptly.
- Hostlight owns the TCP `Channel` and closes it on timeout/cancellation.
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
