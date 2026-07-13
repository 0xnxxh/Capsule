# Component Guidelines

## Scenario: Host and security workbench surfaces

### 1. Scope / Trigger

- Trigger: changing Host rail/detail/editor, Vault, Known Host, passphrase, Host
  deletion, or metadata/Vault restore presentation.

### 2. Signatures

- `HostHealth.init(snapshot:now:)`
- `HostDetailView` / `HostEditorSheet` / `HostRail`
- `VaultSheet` / `KnownHostSheet` / `PassphraseSheet`
- `OneTimeSecretInput.take(_:)`
- `CapsuleMessageModal` / `View.capsuleErrorOverlay(message:)`

### 3. Contracts

- Views project `SnapshotFreshness` and `HostHealth`; they do not create a
  second freshness rule or optimistically mutate snapshots.
- `loading`, `neverRefreshed`, `fresh`, `stale`, `lastKnown`, and `unavailable`
  have distinct visible regions and stable identifiers. Historical metrics stay
  visible only with an explicit stale/Last-Known label and sample time.
- Typed probe failures retain stage, code, and message as selectable evidence.
- Host editor and security flows use Capsule modal/field/select/toggle/status/
  failure components. Owned flows must not expose default `Form`, alert, or
  confirmation-dialog appearance.
- Standalone sheets keep their designed width, expose a sensible minimum and
  initial height, and allow vertical resizing. `CapsuleModal` owns scrolling so
  long forms remain reachable when a sheet is shortened.
- Sheet presentation boundaries explicitly forward the active `Locale`; a
  sheet must not fall back to English when the main workspace is Chinese.
- `CapsuleField`, `CapsuleSearchField`, and `CapsuleSelect` use the same 36px
  control height. Filter rows use the compact search field without a visible
  label slot, and custom selects hide the system menu indicator to avoid a
  duplicate chevron or a visually shorter control.
- Secret strings remain view-local. Submit paths synchronously copy and clear
  one-time values with `OneTimeSecretInput.take` before creating an async task.
- Restore and delete confirmation overlays hide background accessibility,
  focus an action, support Escape cancellation, and keep the original staged
  validation, Audit, and atomic replacement owners unchanged.
- Static copy resolves through `CapsuleCopy` with English and `zh-Hans` values.

### 4. Validation & Error Matrix

- no snapshot -> `neverRefreshed`, never healthy or empty success.
- failure without prior sample -> `unavailable` + typed FailurePanel.
- failure with prior sample -> `lastKnown` + historical metrics + typed evidence.
- restored or older-than-window sample -> `stale` + provenance/sample time.
- Vault password mismatch -> inline validation; no create task.
- wrong password, damaged backup, Known Host changed, or persistence failure ->
  original error remains observable; no generic success or silent dismissal.
- unsaved passphrase -> copy, clear field, then resume the exact pending request.

### 5. Good/Base/Bad Cases

- Good: an offline Host shows `[stage/code] message`, recovery guidance, and retry.
- Base: an unlocked Vault exposes Host creation while all secret fields stay local.
- Bad: `snapshot.failure == nil` is treated as healthy without checking age, or
  `Task` reads a mutable `@State` secret after the field is cleared.

### 6. Tests Required

- HostHealth projection for never/fresh/warning/stale/Last-Known/unavailable.
- Source policy for stable identifiers and forbidden system-default appearances.
- one-time secret handoff assertion using the exact pre-clear value.
- Core Vault/backup/Known Host tests for staged validation, atomic replacement,
  failure preservation, trust blocking, Audit, and permissions.
- Packaged Computer Use proof for dark/light, English/Chinese, narrow/short,
  empty/filter-empty/stale/offline, Vault validation, and Host editor reachability.

### 7. Wrong vs Correct

#### Wrong

```swift
if snapshot?.failure == nil { Text("Healthy") }
Task { await model.unlockVault(masterPassword: masterPassword) }
masterPassword = ""
```

#### Correct

```swift
let freshness = SnapshotFreshness(snapshot: snapshot, now: model.freshnessNow)
let submitted = OneTimeSecretInput.take(&masterPassword)
Task { await model.unlockVault(masterPassword: submitted) }
```

## Scenario: Responsive workspace shell and navigation

### 1. Scope / Trigger

- Trigger: adding or changing top-level navigation, Host workspace sections,
  Local Runtime sections, breakpoint behavior, or a shell overlay.

### 2. Signatures

- `WorkspaceLayoutMode.init(width:)`
- `WorkspaceView`
- `ApplicationSidebar`
- `HostRail`
- `HostWorkspaceSection`
- `LocalRuntimeSection`
- `DesignSystemGalleryFixture.applyWindowSizeIfNeeded()`

### 3. Contracts

- Window breakpoint derives from current geometry; it is not product state.
- Application Sidebar expand/collapse is a user preference
  (`capsule.sidebarExpanded`, default expanded) and persists until the user
  changes it. Geometry still decides docked labels vs top-layer overlay.
- `>= 1440` docked labeled sidebar is 216px + 304px context rail when expanded.
- `1180...1439` docked labeled sidebar is 216px + 276px context rail when expanded.
- `961...1179` expanded docks 216px labels; collapsed docks 68px centered icons
  with a brand-area expand/collapse control; context rail stays 260px.
- `760...960` always docks an icon-only strip (58px, centered icons). Expanded
  labeled Application Sidebar opens as a top-layer overlay after the icon strip
  (does not cover the docked icon rail). Host/Local Runtime context navigation
  still uses the existing context drawer after the docked strip.
- The product Logo is the expand/collapse control; no adjacent `Capsule`
  wordmark or secondary sidebar symbol is rendered. It stays in the docked icon
  rail for both states so expand and collapse share one pointer target. Every
  docked navigation glyph uses that same 68px or 58px rail slot, so changing
  sidebar width never shifts icon centers. Narrow expand opens a text-only
  labeled flyout after the icon rail (no duplicate icons/toggle); the docked
  control collapses it. Escape/scrim dismisses the flyout without requiring the
  preference to clear; collapsing the control clears the preference.
- Host selection and all execution state remain in `AppModel`; Host tab and Local
  Runtime section selection are presentation state.
- Narrow drawers preserve the Application Sidebar visually, hide background
  content from accessibility, expose a scrim/close/Escape path, focus close or
  the first field, and return focus to the triggering destination.
- Static shell copy resolves through `CapsuleCopy` and has English + `zh-Hans`
  catalog values. Icon-only controls require label, help, and stable identifier.
- `CAPSULE_WINDOW_WIDTH` / `CAPSULE_WINDOW_HEIGHT` are visual-test controls.
  SwiftUI restoration can override `.defaultSize`, so explicit fixture sizing
  is applied after the window appears. Production launch without these keys is
  not resized programmatically.

### 4. Validation & Error Matrix

- width below 760 -> fixture clamps to 760; app minimum remains 760.
- height below 480 -> fixture clamps to 480; macOS may enforce a taller outer frame.
- resize from narrow to persistent rail -> close the obsolete drawer.
- destination without context navigation -> do not open a drawer.
- `Command-K` outside Hosts -> disabled; in narrow Hosts it opens the drawer and
  focuses search.
- Host change -> Host workspace selection returns to Overview; active work still
  follows the existing AppModel cleanup contract.

### 5. Good/Base/Bad Cases

- Good: 760px shows centered icon sidebar; expand opens labeled overlay after
  the icon strip; Host drawer still has close focus and Escape return.
- Base: 1180px expanded shows labeled sidebar + persistent rail + Host tabs;
  collapsed shows centered 68px icons until the user expands again.
- Bad: labeled narrow overlay covers the docked icon strip, expand state is
  forgotten across launches, or a View stores a second Host/runtime truth.

### 6. Tests Required

- Breakpoint projection at exact 760/960/961/1180/1440 boundaries.
- Stable complete identity for Host and Local Runtime sections.
- String Catalog completeness for shell keys.
- Source-policy markers for identifiers, Escape, focus, background isolation,
  and keyboard commands.
- Packaged Computer Use proof at 760/960/1180/1440 plus short height; compare
  reference and native screenshots in the same input.

### 7. Wrong vs Correct

#### Wrong

```swift
@State private var selectedHostCopy: Host
HSplitView { /* always render every pane */ }
```

#### Correct

```swift
let layout = WorkspaceLayoutMode(width: geometry.size.width)
HostRail(model: model, ...)
HostDetailView(model: model, host: model.selectedHost, ...)
```

#### Wrong

```swift
.defaultSize(width: fixtureWidth, height: fixtureHeight) // assumes restoration cannot win
```

#### Correct

```swift
.defaultSize(width: fixtureWidth, height: fixtureHeight)
.onAppear { fixture.applyWindowSizeIfNeeded() }
```

## Scenario: Remote Docker and Compose workbench

### 1. Scope / Trigger

- Trigger: changing Remote Docker discovery, resource tables, inspectors,
  typed reads, mutation drafts, impact review, progress, or outcome surfaces.

### 2. Signatures

- `RemoteDockerView` / `RemoteDockerResourceInspector`
- `RemoteDockerWorkbenchLayout.init(width:)`
- `RemoteDockerResourceSelection`
- `RemoteDockerMutationForm` / `RemoteDockerMutationStatusView`
- `RemoteDockerUIFixture.applyIfEnabled(to:environment:)`

### 3. Contracts

- AppModel and CapsuleCore remain the only owners of Host-bound snapshots,
  capability versions, immutable requests/plans, drift checks, outcomes, and
  post-action truth. Views never render Docker shell commands or mutate rows
  optimistically.
- Containers, Images, and Compose use typed Host-bound selection. Tables own
  scoped horizontal/vertical overflow, top-leading initial position, and
  Up/Down keyboard selection; they must not force window-level overflow.
- Widths below 900 use an overlay inspector; larger widths use the split
  inspector. Overlay Inspector and mutation review hide/ignore the background
  accessibility subtree and disable background hit testing.
- `fresh`, `stale`, `lastKnown`, `unavailable`, empty, and filter-empty remain
  visually distinct. Last-Known keeps sample provenance and exact typed failure.
- Mutation review renders the exact Core plan, Host/baseline/capability binding,
  target/dependency sets, flags, recovery guidance, primary confirmation, and
  elevated confirmation when required. It never implies rollback.
- Static copy and Docker/SSH failure summaries resolve through `CapsuleCopy`
  with English and `zh-Hans` values. Technical evidence may remain selectable.
- `CAPSULE_REMOTE_DOCKER_UI_FIXTURE=1` is an explicit visual-test mode only;
  optional theme/language/state keys may project current, Last-Known, elevated
  review, and outcome-unknown states without starting transport or mutation.

### 4. Validation & Error Matrix

- missing snapshot -> never-refreshed or unavailable, never empty success.
- prior success + failed read -> Last-Known + sample time + localized failure.
- filter hides all rows -> filter-empty with clear action; empty snapshot stays
  a separate scope-empty state.
- narrow inspector -> scrim, close button, background isolation, no duplicate
  inspector behind mutation review.
- elevated impact -> both acknowledgements required before execute enables.
- not-dispatched, verified, executed-unconfirmed, and outcome-unknown remain
  separate terminal presentations.

### 5. Tests Required

- exact 899/900 inspector breakpoint and Host-bound selection identity.
- String Catalog coverage for all `RemoteDockerFailure` and projected SSH copy.
- source policy for stable identifiers, keyboard selection, custom surfaces,
  background isolation, and forbidden system fallback styles.
- fixture assertions for current, Last-Known, elevated review, and unknown outcome.
- dual-version controlled Docker/Compose integration and same-Host CLI parity.
- packaged Computer Use proof for dark/light, English/Chinese, narrow/wide,
  resource scopes, filter-empty, inspector, Last-Known, and destructive review.

## Scenario: Local Runtime resource workbench

### 1. Scope / Trigger

- Trigger: changing Local Runtime Dashboard, Containers, Images, Volumes,
  Networks, Registries, System, History, Diagnostics, or typed action/update
  presentation.

### 2. Signatures

- `LocalRuntimeView` / `LocalRuntimeResourcesView` /
  `LocalRuntimeManagedResourcesView`
- `LocalRuntimeWorkbenchLayout.init(width:)`
- `LocalRuntimeResourceSelection`
- `LocalRuntimeMutationForm` / `LocalRuntimeActionView` /
  `LocalRuntimeUpdateOverlay`
- `LocalRuntimeUIFixture.applyIfEnabled(to:environment:)`
- `LocalRuntimeMetrics.cpuPercentage(usageMicroseconds:intervalSeconds:)`

### 3. Contracts

- AppModel and CapsuleCore remain the owners of discovery, per-domain snapshots,
  capability/version binding, immutable plans, drift validation, five outcomes,
  history, diagnostics, and post-action truth. Views do not render argv or mutate
  resource rows optimistically.
- Every domain preserves its own `availability`, `provenance`, `attemptedAt`,
  `lastSuccessfulSampledAt`, issues, and retained Last-Known values. Dashboard
  counts and resource pages derive from the same inventory.
- Containers, Images, Volumes, Networks, and Registries use typed selection.
  Tables own scoped horizontal/vertical overflow; widths below 900 use an overlay
  inspector and larger widths use the split inspector.
- Registry secrets remain view-local `SecureField` state and cross once through
  typed one-shot stdin. History and diagnostics render bounded redacted models.
- Mutation/update review shows the exact Core plan, executable/arguments,
  binding, targets, dependencies, risk flags, recovery guidance, confirmation,
  drift, and terminal outcome. Elevated irreversible/data-loss impact requires
  the second acknowledgement before execute enables.
- CPU observations are cumulative microseconds. UI labels and formats them as CPU
  time; a single observation must never be converted into a utilization percent
  because no prior counter exists for a truthful delta.
- Static copy and projected typed failures resolve through `CapsuleCopy` with
  English and `zh-Hans` values. Technical IDs, paths, and evidence remain exact.
- `CAPSULE_LOCAL_RUNTIME_UI_FIXTURE=1` is visual-test-only. Theme/language/state
  keys may project current, Last-Known, destructive review, or outcome-unknown
  without invoking the local runtime. Launch the signed app through `open` with
  temporary `launchctl setenv` values because LaunchServices may relaunch the
  bundle and drop a direct child process environment.

### 4. Validation & Error Matrix

- available + zero values -> scope-empty success, not unavailable.
- failed refresh + prior inventory -> Last-Known + sample time + typed failure.
- partial snapshot -> usable typed values + issue list; never all-or-nothing.
- filter hides all rows -> filter-empty with clear action; original snapshot stays.
- unsupported/permission/service failure -> explicit unavailable reason and
  recovery; no mock success or fallback inventory.
- elevated plan -> exact-plan and impact acknowledgements both required.
- cancel before dispatch -> not-dispatched; cancel/timeout after dispatch may be
  outcome-unknown and must not imply rollback.
- registry secret empty -> execute disabled; submitted secret is copied and
  cleared before async work and never enters history/Audit/metadata.

### 5. Good/Base/Bad Cases

- Good: a timed-out refresh keeps four retained containers with Last-Known
  provenance and localized timeout evidence.
- Base: a current container table shows derived CPU %, memory, state, sample time,
  and typed inspector/actions from one inventory.
- Bad: a view replaces a failed snapshot with `[]`, displays cumulative CPU
  microseconds as usage, or assembles `container delete --force` itself.

### 6. Tests Required

- exact 899/900 inspector breakpoint and typed resource-selection identity.
- CPU duration conversion, all static/dynamic copy, and every typed failure in
  English and Simplified Chinese.
- source policy for stable identifiers, shared surfaces, background isolation,
  and forbidden system-default `Form`/alert/confirmation appearances.
- fixture assertions for current, Last-Known, destructive review, and unknown
  outcome without starting `ProcessRunner`.
- controlled Apple runtime update/resource integrations, packaged UI CLI parity,
  real-state preservation, and zero fixture residue.
- packaged Computer Use proof for dark/light, English/Chinese, 760/1180/1440,
  short height, drawer, resource table, Last-Known, and destructive review.

### 7. Wrong vs Correct

#### Wrong

```swift
Text("CPU \(Double(stats.cpuUsageMicroseconds ?? 0) / 10_000)%")
model.localRuntimeResources = .loaded(removingRowOptimistically)
```

#### Correct

```swift
let seconds = LocalRuntimeMetrics.cpuSeconds(usageMicroseconds: usage)
Task { await model.executeLocalRuntimeResourceAction(...) }
```

## Scenario: Shared modal scrim with feature-owned interaction

### 1. Scope / Trigger

- Trigger: adding or changing an in-window modal, review, destructive action,
  outcome overlay, restore flow, or terminal paste/handoff overlay.

### 2. Signatures

- `CapsuleModalScrim(content:)`
- Feature-owned modal content such as `CapsuleModal`, `CapsuleMessageModal`,
  `RemoteDockerMutationStatusView`, `LocalRuntimeActionView`, or
  `LocalRuntimeUpdateOverlay`.

### 3. Contracts

- `CapsuleModalScrim` owns only shared presentation: semantic theme, opacity,
  safe-area coverage, shadow, outer padding, and stable scrim identifier.
- The feature remains the owner of focus target/trap/return, Escape/default/
  cancel actions, hit-testing and accessibility background isolation, immutable
  request/plan binding, dispatch, and cleanup.
- New feature overlays must compose the shared scrim instead of copying
  `Color.black.opacity(...).ignoresSafeArea()` and modal chrome.
- Sharing the scrim must not merge feature-specific modal content or create a
  generic execution/review coordinator.

### 4. Validation & Error Matrix

- missing shared scrim -> source-policy failure; fix before visual approval.
- shared scrim but background still interactive/exposed -> feature isolation
  failure; the scrim does not silently compensate.
- Escape/default/cancel behavior missing -> feature contract failure.
- theme/high-contrast/reduced-motion projection changes -> design-system tests
  and affected packaged flow must be rerun.

### 5. Good/Base/Bad Cases

- Good: Docker review, Vault restore, Terminal paste, and Local Runtime update
  share one scrim while keeping distinct focus and execution owners.
- Base: a non-modal inspector does not use the modal scrim.
- Bad: each overlay copies its own black opacity/padding, or one universal modal
  starts owning every feature's confirmation and dispatch.

### 6. Tests Required

- Source-policy assertion that all owned modal overlays compose
  `CapsuleModalScrim` and no duplicate scrim literals remain.
- High Contrast and Reduced Motion resolution tests.
- Affected feature tests for Escape/default/cancel, focus/background isolation,
  immutable binding, and truthful outcomes.
- Packaged destructive-review recapture after a shared presentation change.

### 7. Wrong vs Correct

#### Wrong

```swift
ZStack {
    Color.black.opacity(0.5).ignoresSafeArea()
    FeatureReview(plan: plan)
        .padding(24)
}
```

#### Correct

```swift
CapsuleModalScrim {
    FeatureReview(plan: plan) // feature still owns focus, cancel, and execution
}
```

> How components are built in this project.

---

## Overview

<!--
Document your project's component conventions here.

Questions to answer:
- What component patterns do you use?
- How are props defined?
- How do you handle composition?
- What accessibility standards apply?
-->

(To be filled by the team)

---

## Component Structure

<!-- Standard structure of a component file -->

(To be filled by the team)

---

## Props Conventions

<!-- How props should be defined and typed -->

(To be filled by the team)

---

## Styling Patterns

<!-- How styles are applied (CSS modules, styled-components, Tailwind, etc.) -->

(To be filled by the team)

---

## Accessibility

<!-- A11y requirements and patterns -->

(To be filled by the team)

---

## Common Mistakes

<!-- Component-related mistakes your team has made -->

(To be filled by the team)
