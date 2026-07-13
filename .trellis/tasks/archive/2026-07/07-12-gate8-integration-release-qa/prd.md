# Integration and Release QA

## Goal

Prove the complete native Gate 8 redesign against the original goal, all
cross-child contracts, and Gate 0-7 regression requirements, then converge the
authoritative documentation and parent task.

## Dependency

Starts only after the first seven Gate 8 children are committed and archived.

## Requirements

- Audit every goal requirement and named state against authoritative current
  code, tests, packaged runtime behavior, screenshots, and documents.
- Execute Dark/Light x English/Simplified Chinese at 760/960/1180/1440 widths
  and short heights; verify live System appearance behavior.
- Verify loading, empty, filter-empty, fresh, stale, Last-Known, partial,
  unsupported, permission denied, failure, executed-unconfirmed,
  outcome-unknown, destructive, and drift-blocked flows.
- Verify VoiceOver names/order, keyboard paths, focus trap/return, reduced
  motion, 200% text scaling, and stable UI identifiers.
- Run clean build, full unit, relevant controlled integrations, benchmark,
  secret scan, package, plist, codesign, isolated launch, and packaged UI smoke.
- Produce same-state side-by-side comparisons; fix and recapture every P0-P2.
- Update design, product, architecture, security, QA, PLAN, TASKS, evidence, and
  state labels without claiming unverified behavior.

## Acceptance Criteria

- [x] Requirement-by-requirement parent completion audit has direct evidence for
      every explicit goal item and no missing/indirect proof.
- [x] Final design QA reports no unresolved P0/P1/P2.
- [x] All automated, controlled integration, packaging, signing, and isolated
      runtime gates pass.
- [x] Gate 0-7 behavior and four execution boundaries have no regression.
- [x] All children and parent have reviewable commits and are archived; no push
      occurs without a separate request.
