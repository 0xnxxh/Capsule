# Error Handling

## Scenario: Typed local process and Apple container discovery

### 1. Scope / Trigger

- Trigger: any local executable submitted by `LocalProcessRunner` or any
  read-only Apple `container` discovery operation.

### 2. Signatures

- `LocalProcessRequest.init(executableURL:arguments:environment:timeoutSeconds:outputPolicy:)`
- `LocalProcessRunner.execute(_:)` / `cancel(requestID:)` / `cancelAll()` / `activity()`
- `AppleContainerAdapter.render(_:)` / `parse(_:for:)`
- `AppleContainerCoordinator.discover(sampledAt:)`

### 3. Contracts

- Local execution accepts an absolute executable URL plus argv, explicit
  allowlisted environment, timeout `0.05...900` and bounded output. It never
  accepts a shell command string, stdin or PTY.
- Shell and launcher executables (`sh`, `bash`, `zsh`, `env`, `sudo`, etc.) are
  rejected before process launch. Product adapters own every permitted argv.
- stdout/stderr remain separate; per-stream and combined limits fail closed.
  Non-zero exit remains a structured `LocalProcessResult` for the typed adapter
  to interpret.
- Discovery keeps host support, binary, version, service, capability and running
  resource facts independent. A stopped service cannot erase a valid installed
  version, and an unsupported host cannot execute the CLI.
- Some Apple read commands can return structured truth with non-zero exit.
  `container system status --format json` currently returns valid
  `status: unregistered` JSON with exit `1`. The adapter may accept this only
  after the exact typed payload parses to a documented state. Non-zero plus
  missing/malformed/unknown output is still a command failure.

### 4. Validation & Error Matrix

- relative URL, control argv, invalid timeout -> `invalidRequest`.
- shell/launcher executable -> `forbiddenExecutable`.
- unapproved environment key/value -> `invalidEnvironment`.
- output bounds invalid -> `invalidOutputPolicy`.
- launch/pipe failure -> `launchFailed` / `ioFailure`.
- timeout/cancel -> `timedOut` / `cancelled`, then zero tracked operations.
- per-stream/combined overflow -> `outputLimitExceeded(stream)`.
- unsupported host or missing binary -> discovery state; no CLI execution.
- Apple version below supported lane -> `unsupportedVersion`.
- typed status non-zero + recognized structured state -> parsed service truth.
- typed status non-zero + malformed/unknown output -> `commandFailed(status)`.

### 5. Good/Base/Bad Cases

- Good: fixed `/usr/local/bin/container` argv returns bounded JSON and discovery
  reconciles with direct CLI without changing service state.
- Base: service is unregistered; version/capabilities remain visible and running
  resource count is explicitly unavailable.
- Bad: a generic runner accepts `/bin/sh -c`, inherits the full process
  environment, or rejects all non-zero status before parsing typed CLI truth.

### 6. Tests Required

- Unit: request/environment/output validation, forbidden launchers, both
  streams, non-zero preservation, independent/combined overflow, timeout,
  cancellation and zero activity.
- Adapter: exact argv, supported version lanes, service running/stopped/
  unregistered, capability help, malformed output and non-zero priority.
- Coordinator: unsupported/missing paths execute no CLI; partial discovery facts
  remain visible after one parser failure.
- Read-only integration: snapshot CLI version/status/receipt before and after,
  assert direct parity and byte-for-byte unchanged runtime truth.

### 7. Wrong vs Correct

#### Wrong

```swift
let command = "container system status --format json"
guard result.exitStatus == 0 else { throw unavailable }
```

## Scenario: Apple container signed update planning and outcome truth

### 1. Scope / Trigger

- Trigger: Local Runtime checks Apple official metadata, prepares a plan,
  presents System Installer, or verifies the result.

### 2. Signatures

- `RuntimeUpdateRequest` / `RuntimeUpdatePlan` / `RuntimeUpdateConfirmation`
- `AppleContainerVersionManager.prepare()` / `execute(...)`
- `SystemRuntimeUpdateEnvironment`
- `RuntimeUpdateVerification`

### 3. Contracts

- Update planning accepts only a supported host plus consistent binary,
  version, official receipt, service/capability and running-resource evidence.
  Installation planning requires the binary and receipt to be absent.
- Metadata is stable/non-draft/non-prerelease and exact-bound to the
  `apple/container` GitHub API, release tag path, signed package name, size,
  SHA-256 digest and repository download path. No mirror or unsigned fallback.
- Plan and confirmation bind the immutable request, host/binary/tool identities,
  receipt, metadata, impact and expiry. Execution revalidates before download
  and again immediately before Installer handoff.
- A running service blocks execution. The only expected service transition is
  reviewed running → explicit stopped/unregistered with zero unavailable
  running-resource state; all other drift fails closed.
- Download uses a private run-scoped directory and exact size/digest checks.
  Package signature validation and System Installer presentation are separate
  typed gates; no `sudo`, direct `installer`, password capture or helper.
- Handoff is not success. Production polls bounded fresh CLI/receipt/service/
  smoke truth for up to five minutes. Result remains `verified`,
  `executedUnconfirmed`, `partialUpdate`, or `outcomeUnknown`.
- Cancellation before handoff is `notDispatched`; cancellation after handoff is
  `outcomeUnknown`. No branch claims rollback or mock success.

### 4. Validation & Error Matrix

- metadata/source/asset/digest/signature mismatch → blocked, no handoff.
- receipt/version/helper/host/resource drift → `stateDrift`, no handoff.
- service running → `serviceMustBeStopped`, no download.
- cancellation before handoff → cleanup + `notDispatched(.cancelled)`.
- cancellation/verification failure after handoff → `outcomeUnknown`.
- CLI/receipt disagreement → `partialUpdate`.
- matching CLI + receipt but failed smoke → `executedUnconfirmed`.

### 5. Good/Base/Bad Cases

- Good: exact plan is confirmed, service is explicitly stopped, signed package
  is handed to Installer, and fresh CLI/receipt/service/smoke truth verifies.
- Base: installed version is current, so no executable plan is produced.
- Bad: treating `open Installer.app` exit zero as installed success, silently
  running Apple's update script, or retrying through an unsigned/mirror asset.

### 6. Tests Required

- Metadata URL/release/asset/digest/size and immutable binding tests.
- Private download, signature, receipt, tool identity and handoff argv tests.
- Cancellation before/after handoff, drift, partial, unconfirmed and unknown.
- Controlled fixture CLI parity plus initial/final real runtime fingerprints.

### 7. Wrong vs Correct

#### Wrong

```swift
try run("sudo installer -pkg \(path) -target /")
return .verified
```

#### Correct

```swift
let outcome = try await manager.execute(plan: plan, confirmation: confirmation)
// `verified` is available only after fresh CLI + receipt + service + smoke truth.
```

#### Correct

```swift
let request = AppleContainerReadRequest(operation: .systemStatus, ...)
let service = try adapter.parse(result, for: request)
// Exit 1 is accepted only when the typed JSON proves a documented service state.
```

## Scenario: Apple registry one-shot secret input and credential truth

### 1. Scope / Trigger

- Trigger: Apple `container registry login/logout`, authenticated loopback image
  transfer, or any change to local-process stdin or registry credential ownership.

### 2. Signatures

- `OneShotRegistrySecret.init(_:)` / `take()`
- `LocalRegistrySecretInputRequest`
- `LocalRegistrySecretInputRunner.execute(_:)` / `cancel(requestID:)` /
  `cancelAll()` / `activity()`
- `AppleContainerRegistryActionCoordinator.prepare(...)` / `execute(...)`
- Controlled fixture: `scripts/integration/local-runtime-resources.sh`

### 3. Contracts

- Apple CLI Keychain domain `com.apple.container.registry` is the sole registry
  secret owner. Capsule never reads or enumerates existing entries and never copies
  a registry secret into Capsule Vault or metadata.
- The generic `LocalProcessRunner` remains stdin-free. Only the typed registry-login
  request may write stdin, and its argv is exactly `registry login --scheme <scheme>
  --username <account> --password-stdin <endpoint>`.
- `OneShotRegistrySecret.take()` succeeds once. The runner writes those bytes to the
  child pipe, closes it immediately, zeroes its local buffer, and never exposes the
  value through description, debug output, argv, environment, result, or error.
- Login/logout plans bind binary, service, capability, endpoint, account, sampled
  registry identity, preview and confirmation. Fresh `registry list --format json`
  metadata is the only verification truth; exit zero alone is not verified.
- Authenticated image push/pull is allowed only for `capsule-g7-*` loopback endpoints
  and references under the exact `endpoint/runID/` path boundary. Production or
  prefix-collision references fail before dispatch.
- Real integration may switch to an isolated temporary Keychain only after capturing
  the exact default and search list. Cleanup restores both states and proves protected
  inventory/credentials unchanged without reading pre-existing secret entries.

### 4. Validation & Error Matrix

- empty, NUL-containing, reused or oversized secret -> `invalidRequest` /
  `requestStale`, no second dispatch.
- non-loopback HTTP endpoint or non-run-scoped authenticated reference ->
  `registryNotAuthorized`.
- endpoint/account/credential timestamp drift -> `stateDrift`, no dispatch.
- launch/pipe/output failure -> exact `LocalProcessFailure`; secret remains absent.
- timeout/cancel before dispatch -> `notDispatched`; after possible dispatch ->
  `outcomeUnknown`; neither claims rollback.
- metadata missing after login or still present after logout ->
  `executedUnconfirmed` or `partialApplication` according to fresh truth.
- Keychain capture/restore or cleanup proof failure -> controlled lane fails and Gate
  verification is blocked.

### 5. Good/Base/Bad Cases

- Good: UI clears the field, one immutable secret reaches one login process, fresh
  endpoint/account metadata appears, authenticated loopback transfer succeeds, and
  the temporary Keychain plus run-scoped resources are removed.
- Base: logout removes the exact endpoint/account identity; no secret value is queried.
- Bad: adding optional stdin to `LocalProcessRequest`, placing a password in argv/env,
  using endpoint-prefix matching without a path separator, or restoring only the
  default Keychain while leaving the search list changed.

### 6. Tests Required

- Unit: one-shot consumption, redacted description, exact argv/env, timeout/cancel,
  output limits, endpoint/account drift, exact reference-boundary rejection and zero
  runner activity after terminal outcome.
- Persistence/security: metadata/history/Audit/diagnostics/backup/source/diff canary
  scans contain no registry secret or stdin payload.
- Controlled integration: volume/network lifecycle, registry login/logout,
  authenticated loopback push/pull, pre/post inventory equality, service restoration,
  Keychain default/search-list restoration and zero run-scoped residue.

### 7. Wrong vs Correct

#### Wrong

```swift
let request = LocalProcessRequest(arguments: ["registry", "login", "--password", secret])
try await runner.execute(request)
```

#### Correct

```swift
let oneShot = try OneShotRegistrySecret(submittedSecret)
let request = try registryAdapter.renderLogin(boundAction, secret: oneShot)
let result = try await registryRunner.execute(request)
```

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
- When an inbound frame exceeds an output bound, stop accumulating that stream, remember the exact overflow failure and discard later bytes until the channel reaches its normal terminal state. Publish the failure from handler removal; timeout/cancellation remains the bounded mechanism for a remote producer that never terminates. Do not close a NIOSSH child channel from the read callback or an adjacent read-complete callback because parent-level buffered packets may still require receive-window bookkeeping.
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
- stdout/stderr/combined overflow -> `remoteCommandOutputLimitExceeded(stream)` after the remote channel terminates; memory remains capped and timeout/cancellation still guarantees bounded cleanup.
- invalid UTF-8 -> `remoteCommandInvalidEncoding(stream)`.
- no exit status -> `remoteCommandMissingExitStatus`.
- non-zero -> `remoteCommandRemoteExit(result)` with both streams, status and duration.
- timer/targeted cancel/parent cancellation -> exact `operationTimedOut` / `operationCancelled` in under three seconds for controlled blackhole/sleep fixtures.

### 5. Good/Base/Bad Cases

- Good: a command writes both streams, exits `0`, returns structured data, and activity is zero.
- Base: a command exits non-zero and the UI can still show its captured stdout/stderr/status/duration.
- Bad: `cancel(requestID:)` closes/removes a channel but never resolves the execution race, allowing a later remote exit to appear successful.
- Bad: cancellation awaits child close before starting transport close, so `sleep 30` or an APT hook delays cancel for 30 seconds.
- Bad: an output handler publishes failure and closes the child from `channelRead` or child `channelReadComplete`; NIOSSH may still deliver parent-buffered packets whose receive-window update requires an active child state.

### 6. Tests Required

- Unit: immutable preview equality; command/timeout/environment/policy validation; separate streams; missing/duplicate exit; independent/combined limits; output-limit failure is deferred until handler removal without further accumulation; per-stream UTF-8; immediate cancellation allocates no resources.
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

## Scenario: Typed Remote Docker and Compose mutation lifecycle

### 1. Scope / Trigger

- Trigger: any container, image, or Compose action sent through the selected Host SSH transport.

### 2. Signatures

- `RemoteDockerCoordinator.prepare(intent:sampledAt:unsavedPassphrase:)`
- `RemoteDockerCoordinator.mutate(plan:confirmation:revalidationSampledAt:verificationSampledAt:unsavedPassphrase:)`
- `RemoteDockerAdapter.render(_ request: RemoteDockerMutationRequest)`
- `RemoteDockerExecuting.execute(request:credential:unsavedPassphrase:knownHost:)`
- Controlled matrix env: `CAPSULE_DOCKER_LANE`, `CAPSULE_DOCKER_RUN_ID`, `CAPSULE_DOCKER_SSH_PORT`, `CAPSULE_DOCKER_EXPECTED_VERSION`, `CAPSULE_COMPOSE_EXPECTED_VERSION`.

### 3. Contracts

- `RemoteDockerMutationIntent` binds request ID, complete Host value, typed action and bounded timeout. Preparation samples fresh CLI truth and produces one immutable `RemoteDockerMutationPlan` containing request, capability version, baseline `sampledAt`, exact targets/dependencies and risk flags.
- `RemoteDockerMutationConfirmation` binds the plan ID, request ID and complete request/impact value. The coordinator revalidates Host, credential, known-host, capability, target state, dependencies and rendered command before dispatch.
- `RemoteDockerAdapter` is the only owner of Docker/Compose mutation command rendering, version differences, required `--help` probes and parser/capability mapping. UI, AppModel, coordinator and service never build mutation shell strings.
- Image list identity and image-remove dispatch bind the exact Host + image ID + repository reference. Multiple tags sharing one digest remain distinct UI rows; remove renders the confirmed `repository:tag`, and post-action verification requires that exact reference to disappear without treating a surviving alias as the selected target.
- Mutation execution never performs optimistic snapshot edits. A terminal result is one of `notDispatched`, `verified(freshSnapshot)`, `executedUnconfirmed`, or `outcomeUnknown(optionalFreshSnapshot, failure)`.
- Cancellation closes tracked SSH resources but never claims rollback. If dispatch may have happened, the coordinator attempts a safe refresh and publishes `outcomeUnknown` even when the refreshed truth is available.
- A raw Swift `CancellationError` from the injected executor is normalized to
  `.ssh(.operationCancelled)` at the service boundary. Mutation after possible
  dispatch still publishes `outcomeUnknown`; callers never observe an untyped
  cancellation escape or a false rollback/success.
- Container exec is non-interactive argv execution only: no PTY, stdin stream, environment injection or shell textarea.
- Docker TCP, automatic installation, sudo fallback, socket permission changes and docker-group changes remain prohibited.

### 4. Validation & Error Matrix

- Host/action identity mismatch -> `hostMismatch` before dispatch.
- Timeout/token/service/reference bounds fail -> `invalidRequest`.
- Capability absent -> `unsupportedCapability`.
- Exact inspect/config impact unavailable -> `impactUnavailable`; no weak preview.
- Confirmation does not equal the prepared binding -> `confirmationMismatch` / `confirmationRequired`.
- Host, capability, target, dependency, config or rendered command changed -> `stateDrift`; user must prepare again.
- Remote command not dispatched -> `notDispatched(failure)`.
- Remote exit/result received but refresh or postcondition fails -> `executedUnconfirmed(failure)`.
- Timeout/cancellation/transport loss after possible dispatch -> `outcomeUnknown`; safe refresh is attempted.
- Executor throws raw `CancellationError` -> `.ssh(.operationCancelled)`;
  pre-dispatch read fails explicitly, mutation uses `outcomeUnknown` after the
  dispatch boundary.
- Parser, output limit or encoding failure is explicit; empty output is never converted to success unless that typed operation permits it.

### 5. Good/Base/Bad Cases

- Good: one typed intent becomes one plan, one exact confirmation and one adapter-rendered command; fresh CLI truth confirms the result.
- Base: remote exit 0 followed by unavailable refresh is shown as executed but unconfirmed.
- Bad: UI assembles `docker compose down`, coordinator rebuilds the request after confirmation, cache state changes optimistically, or cancellation is labelled rolled back.

### 6. Tests Required

- Unit: every typed rendering/validation/capability branch, canonical impact, confirmation binding, drift, postcondition, malformed output and all four outcomes.
- Unit: injected executor raw `CancellationError` normalization for read and
  mutation, including exact typed failure and terminal outcome.
- Integration: Docker 24.0.9/Compose 2.24.7 and Docker 27.5.1/Compose 2.32.4 through real SSH; every mutation action, non-zero/partial application, timeout, cancellation, large output and zero tracked resources.
- Fixture resources must use `capsule-g4-*` run labels/names and refuse non-loopback or unknown lane configuration. Cleanup asserts an empty run-scoped inventory.

### 7. Wrong vs Correct

#### Wrong

```swift
let command = "docker container rm --force \(container.id)"
await remoteCommand.execute(command)
snapshot.containers.removeAll { $0.id == container.id }
```

#### Correct

```swift
let plan = try await coordinator.prepare(intent: typedIntent)
let confirmation = RemoteDockerMutationConfirmation(
    plan: plan,
    previewConfirmed: true,
    elevatedConfirmed: true
)
let outcome = try await coordinator.mutate(
    plan: plan,
    confirmation: confirmation
)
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
