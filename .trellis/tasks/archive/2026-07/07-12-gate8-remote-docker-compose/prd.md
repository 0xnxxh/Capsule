# Remote Docker and Compose

## Goal

Migrate remote Docker/Compose discovery, tables, inspectors, details, and typed
mutation reviews to the Precision Workbench without changing the remote Docker
execution boundary.

## Dependency

Starts after Design Foundation and Responsive Shell are complete.

## Requirements

- Build responsive Images, Containers, and Compose resource workspaces with
  keyboard selection, scoped overflow, inspectors, logs/stats/ports/inspect and
  capability/version/sample context.
- Distinguish loading, empty, filter-empty, fresh, stale, Last-Known, partial,
  missing binary, daemon unavailable, permission denied, unsupported output,
  parser failure, SSH failures, timeout, and cancellation.
- Redesign typed mutation draft, immutable impact, destructive acknowledgement,
  drift block, executing/cancel, verified, executed-unconfirmed, partial, and
  outcome-unknown surfaces.
- Preserve Host binding, capability binding, no Docker TCP/sudo workaround,
  bounded memory-only output, Audit/redaction, and post-action CLI truth.

## Acceptance Criteria

- [x] Tables/inspectors are usable at all target sizes without window-level
      overflow and have complete keyboard/VoiceOver behavior.
- [x] Read and mutation state truth remains Host-bound and exact; no optimistic
      resource mutation is introduced.
- [x] Dual-version controlled Docker/Compose regression and packaged UI parity
      pass with the new presentation.
- [x] Theme/locale/state screenshots, full checks, docs, commit, and archive are
      complete with no P0-P2.
