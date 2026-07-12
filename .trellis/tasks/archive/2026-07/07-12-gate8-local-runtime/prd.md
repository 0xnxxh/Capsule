# Local Runtime

## Goal

Migrate the Apple `container` Dashboard, resources, registries, System, History,
Diagnostics, and typed action flows to a coherent Precision Workbench workspace.

## Dependency

Starts after Design Foundation and Responsive Shell are complete.

## Requirements

- Build a consistent Local Runtime subnavigation and resource workspace for
  Dashboard, Containers, Images, Volumes, Networks, Registries, System, History,
  and Diagnostics.
- Preserve runtime-only truth, per-domain sampled/stale/Last-Known/partial state,
  capability/version context, typed action plans, drift, five outcomes, and
  post-action refresh.
- Preserve local ProcessRunner boundaries, absolute executable + argv rules,
  allowlisted environment, bounded output, no shell, and explicit failures.
- Keep registry secret in view-local SecureField/one-shot stdin; History and
  Diagnostics remain bounded and privacy-safe.
- Localize owned copy and add responsive tables, inspectors, filters, keyboard,
  focus, VoiceOver, and stable identifiers.

## Acceptance Criteria

- [ ] Every Local Runtime domain presents truthful empty/loading/stale/partial/
      unsupported/permission/failure/outcome states consistently.
- [ ] No action optimistically changes resource truth; exact plan,
      confirmation, drift, outcome, and refresh tests remain green.
- [ ] Controlled Apple runtime fixtures and packaged UI parity prove behavior
      without unapproved real runtime mutation or residue.
- [ ] Theme/locale/size/state screenshots, full checks, docs, commit, and archive
      are complete with no P0-P2.
