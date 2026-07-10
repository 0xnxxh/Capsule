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
