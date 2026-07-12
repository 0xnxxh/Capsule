# ADR 0003: Apple Registry Credential Ownership and Secret Input Boundary

- Status: Accepted
- Date: 2026-07-12

## Context

Gate 7 needs Apple `container registry login/logout` without exposing or duplicating
registry secrets. Apple CLI owns its registry credentials in its own Keychain domain.
Capsule's existing SSH credential contract intentionally uses the encrypted Capsule
Vault and does not use Apple Keychain. The normal local-process boundary also forbids
stdin.

## Decision

1. Apple CLI Keychain is the sole owner of Apple registry secrets. Capsule never reads,
   enumerates, imports, displays, persists, exports, or directly deletes those secret
   values.
2. Capsule passes a login secret once through a dedicated typed registry-login runner.
   The secret is written only to child stdin, the pipe is closed immediately, and the
   value is absent from argv, environment, preview, results, errors, Audit, History,
   logs, diagnostics, fixtures, metadata, backups, and source control.
3. The generic `LocalProcessRunner` remains stdin-free. The new contract cannot execute
   arbitrary commands or accept arbitrary stdin.
4. Login/logout plans bind normalized endpoint, account, CLI identity, capability, and
   sampled registry metadata. Logout requires an exact endpoint/account match before
   dispatch even though the Apple command deletes by endpoint.
5. Fresh registry-list metadata is the only post-action truth. Exit status alone is not
   verification, and cancellation never claims rollback.
6. Authenticated integration is loopback-only and may use a temporary isolated Keychain
   only when the original default/search-list state can be captured and restored without
   reading pre-existing entries. Otherwise the lane is blocked explicitly.

## Consequences

- SSH Vault behavior and the product's no-Keychain-auto-unlock contract remain unchanged.
- Capsule may persist only non-secret registry identity and redacted outcome metadata.
- A future generic stdin runner, direct Security.framework credential ownership, token
  refresh storage, or production-registry mutation requires a replacement ADR.

## Rejected Alternatives

- Copying registry secrets into Capsule Vault: creates two owners and ambiguous logout.
- Direct Capsule Keychain access: risks enumerating or deleting unrelated Apple entries.
- Secret in argv or environment: observable outside the intended child-stdin lifetime.
- Reusing generic `LocalProcessRunner` with arbitrary stdin: expands the local execution
  surface beyond the Gate 7 registry requirement.
