# Gate 8 Precision Workbench UI UX Redesign

## Goal

Deliver the complete native SwiftUI redesign defined by
`docs/design/CODEX-UI-UX-REDESIGN-GOAL.md` and
`docs/design/00-design-system.md` without regressing any Gate 0-7 behavior,
security boundary, runtime-truth contract, or cleanup guarantee.

## Authoritative Sources

- `docs/design/CODEX-UI-UX-REDESIGN-GOAL.md`
- `docs/design/00-design-system.md`
- `docs/design/prototype/README.md`
- `docs/design/prototype/design-qa.md`
- `docs/product/02-requirements.md`
- `docs/engineering/00-architecture.md`
- `docs/security/00-security-policy.md`
- `docs/qa/00-verification.md`

## Requirements

### G8-R1 Unified visible design system

- Native surfaces use one semantic Light/Dark/High Contrast token system and
  shared typography, spacing, radius, border, focus, disabled, and status
  contracts.
- Product UI may use SwiftUI semantic primitives internally, but the visible
  appearance of core buttons, fields, pickers, segmented controls, toggles,
  tables, empty states, failures, modals, alerts, sheets, and destructive
  reviews must be Capsule-owned and consistent.
- Terminal colors derive from the application appearance while preserving ANSI
  meaning and without rebuilding an active SSH session.

### G8-R2 Unified interaction language

- Similar actions share the same open, validate, review, execute, outcome, and
  recovery sequence.
- Loading, empty, filter-empty, fresh, stale, Last-Known, partial, unsupported,
  permission denied, failure, executed-unconfirmed, outcome-unknown, and drift
  states remain distinct and visible.
- Overlay surfaces provide scrim, close action, Escape, focus containment and
  return, and background isolation.

### G8-R3 Responsive native workspace

- The application works at 760, 960, 1180, and 1440 point widths and at 480,
  600/650, and 760 point heights.
- There is no window-level horizontal overflow, overlapping persistent action,
  inaccessible modal footer, or overlay without an exit model.
- Hosts and Local Runtime use adaptive rail/drawer/inspector behavior consistent
  with the validated prototype.

### G8-R4 Copy and localization

- Static user-facing copy is sourced from a String Catalog and is not assembled
  from localized fragments inside Views.
- Follow System, English, and Simplified Chinese switch immediately in-app;
  dates, numbers, durations, bytes, percentages, units, and plurals use the same
  locale.
- Raw command output, paths, Host names, IDs, image references, and stable event
  identifiers remain untranslated.

### G8-R5 Appearance

- System, Light, and Dark are real modes. System follows live macOS appearance.
- Theme and locale changes apply to the application and Terminal without an app
  restart.
- Focus, selection, disabled, status, secondary text, and code surfaces retain
  sufficient contrast in both palettes.

### G8-R6 Preserve verified behavior

- Host/Vault/Known Host, Remote Command, Terminal, Remote Docker/Compose, Local
  Runtime, Audit, and Settings preserve current typed errors, immutable request
  and confirmation binding, drift checks, post-action truth refresh,
  redaction, timeout, cancellation, and owned-resource cleanup.
- The redesign does not merge the four execution boundaries, add a universal
  runner, introduce Docker TCP/sudo fallback, persist runtime snapshots, or move
  secret ownership into Views.
- No dependency, persistence schema change, real remote mutation, or production
  runtime mutation is included without its separately required authorization.

## Ordered Child Tasks

1. `07-12-gate8-design-foundation`
2. `07-12-gate8-responsive-shell`
3. `07-12-gate8-hosts-security`
4. `07-12-gate8-commands-terminal`
5. `07-12-gate8-remote-docker-compose`
6. `07-12-gate8-local-runtime`
7. `07-12-gate8-tools-settings`
8. `07-12-gate8-integration-release-qa`

The children are executed serially. Each child must be implemented, checked,
documented, committed, and archived before the next child starts. The parent is
not an implementation target; it owns cross-child requirements and final audit.

## Acceptance Criteria

- [x] Every requirement in the goal prompt is mapped to a child task and to
      current code, test, document, screenshot, or runtime evidence.
- [x] All eight children are completed, committed with Conventional Commits,
      and archived without push.
- [x] Dark/Light x English/Simplified Chinese passes at 760/960/1180/1440 widths
      and short-window heights; System follows live macOS changes.
- [x] All required truth and failure states are visibly distinct and consistent.
- [x] VoiceOver names, keyboard paths, focus, reduced motion, 200% text scaling,
      and stable UI identifiers pass the final evidence matrix.
- [x] Clean build, full unit tests, relevant controlled integrations, benchmark,
      secret scan, package, plist, codesign, isolated launch, and packaged UI
      smoke pass.
- [x] Final same-state side-by-side design QA has no unresolved P0, P1, or P2.
- [x] Product, architecture, security, QA, PLAN, TASKS, and design-system status
      agree; `Verified` is used only where evidence proves it.

## Out of Scope

- New product capabilities unrelated to the redesign.
- Rewriting CapsuleCore behavior for visual convenience.
- Persistence schema migration, new dependencies, cloud services, or production
  mutation unless separately authorized and proven necessary.
