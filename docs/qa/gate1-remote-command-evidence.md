# Gate 1 Remote Command and Command Snippets Evidence

## Status

Verified on 2026-07-10; implementation and release checks passed. The user approved the work commits, and the parent plus three child Trellis tasks were archived on 2026-07-10.

## Scope

- Single selected-Host one-shot SSH command execution only.
- Immutable preview/execution request with exact Host, actual/redacted command, timeout, output policy, risk, environment restriction and source.
- Structured stdout, stderr, exit status and duration.
- Command Snippet CRUD with text/integer/boolean/choice/secret variables, required/default rules, deterministic POSIX token rendering, risk and environment policy.
- Primary confirmation for every command; additional confirmation for high risk or production.
- Redacted allowlist Audit and in-memory-only command result presentation.
- Minimal SwiftUI Host command and Snippet Library flows.

Excluded: PTY Terminal, Remote Docker/Compose, SFTP, Apple `container` product UI/update, background/scheduled/multi-Host commands, sudo fallback and Command History.

## Automated checks

| Check | Command | Result |
| --- | --- | --- |
| Clean build | `scripts/build.sh --clean` | PASS, debug build completed in 100.68 s |
| Unit and App tests | `scripts/test.sh` | PASS, 105 tests total, 8 controlled-fixture skips, 0 failures |
| Real SSH integration | `scripts/test-integration.sh` | PASS, all Gate 0 and Gate 1 cases |
| Source/secret policy | `scripts/secret-scan.sh` | PASS |
| Release package | `scripts/package-app.sh` | PASS, release build completed in 136.91 s; `build/Capsule.app` created and ad-hoc signed |
| Bundle metadata | `plutil -lint build/Capsule.app/Contents/Info.plist` | PASS |
| Signature | `codesign --verify --deep --strict build/Capsule.app` | PASS |
| Isolated launch | `scripts/launch.sh --verify` | PASS |

The final checks were re-run after the cancellation/Audit lifecycle, scheduler-test admission, and one-time passphrase handoff fixes. The table above records only the final passing results.

## Request, result and policy evidence

- `RemoteCommandRequestTests` proves Preview retains the exact immutable request and validates command/control/size, timeout, environment and output policy.
- `RemoteCommandCoordinatorTests` proves the executor receives the exact request value, Host/environment changes after Preview are blocked, confirmation is required, and one-time private-key passphrase bytes are forwarded without persistence.
- `RemoteCommandOutputTests` proves separate UTF-8 stdout/stderr, explicit exit status, independent/combined output bounds, invalid encoding and structured non-zero result.
- `RemoteCommandServiceTests` proves pre-connect validation allocates zero resources and cancellation cannot register late resources.
- `RemoteCommandCoordinatorTests.testCancelAllWaitsForTerminalAuditCompletion` proves lifecycle cancellation waits for terminal Audit completion, not only transport cleanup.
- `OneTimeSecretInputTests` proves the UI copies a one-time passphrase before synchronously clearing form state, so an async task cannot observe the cleared `@State` value.

## Command Snippet and persistence evidence

- `CommandSnippetRendererTests` covers typed normalization, required/default/optional behavior, choice validation, secret redaction, single-token quoting, quote-context rejection and malformed/unknown placeholders.
- `CommandSnippetPersistenceTests` covers CRUD, normalized duplicate names, missing update/delete, legacy metadata decode, failed-write in-memory preservation and metadata backup canary scan.
- `BackupRestoreTests.testCommandSnippetBackupRestoresAndInvalidDefinitionDoesNotMutate` covers restore success and invalid-definition atomic rejection.
- Start Audit failure blocks executor invocation. Terminal Audit failure preserves the actual remote outcome and sets `auditPersistenceFailed`.
- Serialized Audit tests reject actual command, stdout, stderr and execution secret canaries; allowlisted fields include request/snippet UUID, risk, environment, timeout/output bounds, exit/failure code and duration.

## Controlled real SSH evidence

The integration script uses Apple `container` only to create disposable Debian/OpenSSH fixtures on loopback. It does not connect to a developer-owned server.

Passed cases:

- Gate 0 password, OpenSSH Ed25519 key and protected-key authentication.
- Gate 1 protected-key authentication where the Vault stores no passphrase and `RemoteCommandService` receives it only for the current execution.
- First-use trust, changed-host blocking, authentication failure and unavailable-port transport failure.
- Separate stdout/stderr and explicit exit `0`.
- Non-zero exit with retained stdout/stderr/status/duration.
- Invalid UTF-8 and bounded large-output failure.
- Blackhole timeout and active `sleep` cancellation.
- Zero active operation / transport channel / session channel after every terminal state.
- Actual `apt update` success against a local file APT repository.
- Actual `apt update` non-zero against an invalid local source.
- Actual `apt update` active cancellation through a controlled APT pre-invoke sleep.

The fixture contains no `sudo` command or fallback. Image creation installs fixture dependencies from Debian repositories; the command-under-test APT sources are local fixture paths.

## Packaged UI end-to-end evidence

The release-packaged app was launched with an isolated `CAPSULE_DATA_DIR` and connected only to disposable Debian/OpenSSH fixtures bound to loopback. The UI path verified:

- isolated Vault creation and selected-Host setup;
- manual immutable Preview with exact Host, command, 120-second timeout, output policy and high-risk two-step confirmation;
- first-use host-key trust followed by success with exit `0`, duration, stdout `ui-stdout` and stderr `ui-stderr` shown separately;
- active `sleep 30` cancellation, visible `cancellation` category and absence of the command's post-sleep output;
- Snippet create, typed text value, deterministic POSIX quoting, Preview, execution, edit and delete-confirmation UI;
- secret-variable Preview showing `[REDACTED]`, immediate secret-field clearing and no secret/raw command in isolated metadata or Vault;
- staging-only Snippet blocked on a development Host with `No Compatible Snippets` and disabled Preview;
- unsaved protected-key passphrase flow through passphrase sheet, first-use trust, explicit second passphrase prompt and successful structured result;
- start/trust-failure/retry/success Audit records retained the same request ID while storing no passphrase or command text.

The first completion-audit run exposed a real SwiftUI race: `PassphraseSheet` created a `Task` that captured mutable `@State` and then cleared it, so the task could receive an empty passphrase. A failing App-layer regression was added first, the handoff now copies an immutable value before clearing state, and both packaged UI E2E and controlled real SSH integration pass after the fix.

## Security and privacy

- Execution request/result are runtime-only values and are not fields in `MetadataDocument`.
- Secret variables cannot have defaults and are cleared from view-local form state after request construction.
- One-time private-key passphrases are copied into an immutable handoff value before the UI field is cleared; they are not retained across trust decisions and are explicitly requested again when needed.
- Actual command exists only in the in-memory immutable execution request; UI presentation retains the redacted command.
- stdout/stderr/result are in-memory only; no Command History was added.
- Vault lock, Host edit/delete, metadata/Vault restore and model shutdown cancel and wait for SSH plus terminal Audit completion.
- No Keychain, ssh-agent, silent credential fallback, sudo fallback or mock success was added.

## Known risks

- Swift `String`/`Data` and third-party libraries may copy execution-time secret bytes; Capsule prevents persistence/logging and clears owned UI state but cannot prove whole-process memory zeroization.
- Commands use the remote account's configured shell semantics. Exact preview is not a shell sandbox.
- A pre-Gate-1 binary does not know the new Audit kinds and may reject Gate 1 metadata; preserve a pre-Gate-1 metadata backup before binary rollback.
- The real fixture is local loopback and does not model WAN latency, server throttling or every Linux shell/SSH server variant.

## Decision

Gate 1 passed user review, was committed, and its Trellis task tree was archived.
