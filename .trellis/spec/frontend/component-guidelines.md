# Component Guidelines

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

- Layout derives from current geometry; it is not persisted product state.
- `>= 1440` uses 216px sidebar + 304px context rail.
- `1180...1439` uses 216px sidebar + 276px context rail.
- `961...1179` uses 68px icon sidebar + 260px context rail.
- `760...960` uses 58px icon sidebar + context drawer after the sidebar.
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

- Good: 760px shows icon sidebar + Host drawer with close focus and Escape return.
- Base: 1180px shows labeled sidebar + persistent rail + localized Host tabs.
- Bad: overlay starts at x=0 and covers the Application Sidebar, or a View stores
  a second Host/runtime truth to survive resizing.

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
