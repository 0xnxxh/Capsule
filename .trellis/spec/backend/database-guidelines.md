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
