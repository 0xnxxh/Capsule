# Database Guidelines

## Scenario: Metadata and Vault mutation boundary

### 1. Scope / Trigger

- Trigger: a Host mutation changes both `MetadataStore` and `EncryptedCredentialVault`.

### 2. Signatures

- `MetadataStore.addHost(_:credentialReference:)`
- `MetadataStore.updateHost(_:credentialReference:)`
- `MetadataStore.deleteHost(id:credentialReferenceID:)`
- `EncryptedCredentialVault.restoreCredential(_:)`

### 3. Contracts

- Metadata is one versioned JSON document written by copy-on-write and atomic rename.
- Vault entries are encrypted and atomically replaced independently.
- Create writes Vault first, then one metadata transaction; metadata failure deletes the new Vault entry.
- Update writes Vault first, then one metadata transaction; metadata failure restores the prior Vault entry.
- Delete captures the prior Vault entry, deletes it, then deletes Host/reference metadata atomically; metadata failure restores the Vault entry with the same UUID.

### 4. Validation & Error Matrix

- Missing credential reference -> `missingCredentialReference`.
- Shared credential reference requested for deletion -> `storageWriteFailed`.
- Any atomic write failure -> prior in-memory document remains unchanged and `storageWriteFailed` is visible.

### 5. Good/Base/Bad Cases

- Good: Host and Credential Reference appear or disappear in the same metadata revision.
- Base: deleting a Host while keeping its credential leaves the reference and Vault entry intact.
- Bad: two independent metadata writes create an orphan reference after the first succeeds.

### 6. Tests Required

- Assert combined create/update/delete state and audit ordering.
- Inject a failed metadata write and assert the in-memory document is unchanged.
- Assert Vault restore preserves entry UUID, display name, timestamps, and secret.

### 7. Wrong vs Correct

#### Wrong

```swift
try await store.upsertCredentialReference(reference)
try await store.addHost(host)
```

#### Correct

```swift
try await store.addHost(host, credentialReference: reference)
```

## Scenario: Separate metadata and encrypted Vault backup/recovery

### 1. Scope / Trigger

- Trigger: explicit export or restore from Settings/Vault management.

### 2. Signatures

- `LocalBackupService.exportMetadata()` / `restoreMetadata(_:)`
- `LocalBackupService.exportEncryptedVault()` / `restoreEncryptedVault(_:masterPassword:)`
- `MetadataStore.replaceDocument(_:)`
- `EncryptedCredentialVault.restoreEncryptedBackup(_:masterPassword:requiredEntryIDs:)`

### 3. Contracts

- Metadata backup is the default artifact and contains the versioned metadata document only. It may contain Vault entry UUID references, never credential plaintext, master password, derived key, or Vault ciphertext.
- Encrypted Vault export is a separate explicit action and returns the exact validated encrypted envelope.
- Metadata restore stages decode/schema/reference validation, verifies the on-disk Vault envelope still matches the unlocked in-memory envelope, and requires every referenced Vault entry UUID and credential kind before one atomic metadata replacement.
- Restored successful snapshots receive persisted `restoredAt` provenance and remain stale until a new probe success replaces them; restore never rewrites the real `sampledAt`.
- Vault restore stages envelope/checksum/KDF-range validation, trial decrypt with the supplied password, payload version validation, and current metadata UUID + credential-kind validation before atomic replacement.
- Successful Vault restore zeroizes current/candidate in-memory secret state and returns locked.
- Metadata startup, restore, and every runtime mutation use the same graph/snapshot validation, so a public write API cannot create state that the next startup rejects. Every decode, validation, or write error preserves current file bytes and in-memory state. No empty-store or old-path fallback is allowed.
- Atomic storage writes force parent directories to `0700` and files to `0600`, including pre-existing directories.

### 4. Validation & Error Matrix

- unsupported backup version -> `unsupportedBackupVersion(version)`.
- invalid metadata graph/schema/settings -> `invalidBackup`.
- missing/locked/damaged Vault -> exact `vaultMissing` / `vaultLocked` / `vaultDamaged`.
- missing required Vault IDs -> `vaultCredentialMismatch`.
- UUID present but credential kind mismatched -> `vaultCredentialMismatch`.
- unlocked Vault envelope differs from current on-disk envelope -> `vaultDamaged`.
- unsupported or unsafe Argon2 KDF parameters -> `vaultDamaged` before password derivation.
- wrong Vault backup password -> `vaultAuthenticationFailed`.
- atomic replacement failure -> `storageWriteFailed`, prior state unchanged.

### 5. Good/Base/Bad Cases

- Good: restore encrypted Vault, unlock it, then restore metadata with all references present.
- Base: metadata-only export round-trips Hosts/references/trust/snapshots/settings/Audit without secret canaries.
- Bad: bundling `credentials.vault` into default export, skipping missing references, or replacing before password validation.

### 6. Tests Required

- Canary scan proves password/key/passphrase/master password/Vault ciphertext are absent from metadata backup.
- Invalid version/graph/snapshot metrics, restored-provenance handling, missing/locked/damaged/incomplete Vault, UUID/kind mismatch, unsafe KDF, wrong password, damaged envelope, and failed write leave current data unchanged.
- Successful restored files are owner-only; encrypted Vault export is byte-equivalent to the source envelope.

### 7. Wrong vs Correct

#### Wrong

```swift
try AtomicFileWriter.write(candidate, to: vaultURL)
try await vault.unlock(masterPassword: password)
```

#### Correct

```swift
let staged = try decryptAndValidate(candidate, password, requiredReferences)
try AtomicFileWriter.write(candidate, to: vaultURL)
vault.lock()
```

## Scenario: Command Snippet metadata and redacted Remote Command Audit

### 1. Scope / Trigger

- Trigger: Command Snippet CRUD, metadata backup/restore, or Remote Command start/terminal persistence.

### 2. Signatures

- `MetadataStore.createCommandSnippet(_:)` / `updateCommandSnippet(_:)` / `deleteCommandSnippet(id:)`
- `MetadataDocument.commandSnippets`
- `RemoteCommandCoordinator.execute(request:confirmation:unsavedPassphrase:)`

### 3. Contracts

- `commandSnippets` is additive format-version-1 metadata; legacy documents decode a missing field as `[]`.
- Startup, restore and CRUD use `CommandSnippet.validate` plus unique UUID and normalized-name checks before one atomic document replacement.
- Persistent Snippets contain definitions only. Secret variables cannot have defaults or persisted execution values.
- Remote Command start Audit must persist before SSH execution. Terminal Audit contains only allowlisted identifiers, policy, exit/failure code and duration.
- Command text, display text, stdout, stderr, variable names and variable values are forbidden in Audit.
- A terminal Audit write failure preserves the real remote result and sets `auditPersistenceFailed`; a start Audit write failure blocks execution.

### 4. Validation & Error Matrix

- duplicate normalized name -> `duplicateCommandSnippet`.
- missing update/delete UUID -> `commandSnippetMissing`.
- invalid definition during startup/restore -> `storageReadFailed` / `invalidBackup`.
- failed CRUD or restore write -> `storageWriteFailed`, prior bytes and in-memory state unchanged.
- start Audit failure -> thrown `storageWriteFailed`, executor call count remains zero.
- terminal Audit failure -> remote terminal outcome plus `auditPersistenceFailed == true`.

### 5. Good/Base/Bad Cases

- Good: a valid definition round-trips through metadata backup and execution secret canaries remain absent.
- Base: Gate 0 metadata without `commandSnippets` opens with an empty library.
- Bad: serializing `RemoteCommandExecutionRequest`, command output, or arbitrary redacted payloads into metadata/Audit.

### 6. Tests Required

- CRUD/reopen/legacy-decode/duplicate/missing/write-failure tests.
- Metadata backup restore and invalid-Snippet no-mutation tests.
- Start/terminal Audit failure tests and serialized Audit canary scan.
- Assert request/result stay runtime-only values and are never added to `MetadataDocument`.

### 7. Wrong vs Correct

#### Wrong

```swift
details["command"] = request.displayCommand
try? await store.appendAudit(terminalRecord)
```

#### Correct

```swift
try await store.appendAudit(startAudit(for: request))
let outcome = await executeRemote(request)
let auditFailed = await persistTerminalAudit(outcome) == false
```

> Database patterns and conventions for this project.

---

## Overview

<!--
Document your project's database conventions here.

Questions to answer:
- What ORM/query library do you use?
- How are migrations managed?
- What are the naming conventions for tables/columns?
- How do you handle transactions?
-->

(To be filled by the team)

---

## Query Patterns

<!-- How should queries be written? Batch operations? -->

(To be filled by the team)

---

## Migrations

<!-- How to create and run migrations -->

(To be filled by the team)

---

## Naming Conventions

<!-- Table names, column names, index names -->

(To be filled by the team)

---

## Common Mistakes

<!-- Database-related mistakes your team has made -->

(To be filled by the team)
