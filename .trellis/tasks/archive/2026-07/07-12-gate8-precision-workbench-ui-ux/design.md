# Gate 8 Integration Design

## Architecture

Gate 8 is a presentation migration over the existing architecture:

```
SwiftUI View -> AppModel -> existing Coordinator/Service/Adapter -> existing truth source
```

The redesign adds a shared DesignSystem and adaptive shell but does not move
domain validation, persistence, command rendering, secret ownership, runtime
truth, or cleanup into Views.

## Child Boundaries

- Design Foundation owns tokens, preferences, localization infrastructure,
  reusable primitives, and Terminal theme payload.
- Responsive Shell owns global navigation, rails, drawers, inspectors, and
  breakpoints.
- Hosts/Security, Commands/Terminal, Remote Docker/Compose, Local Runtime, and
  Tools/Settings own their feature presentation and tests.
- Integration/Release QA owns the full matrix and final documentation truth.

Each child may consume completed earlier child APIs but may not silently expand
another child's product scope. Cross-child discoveries return to this design and
the affected child artifacts before implementation continues.

## Compatibility

- Preserve public Core interfaces, metadata, Vault, Audit, and runtime truth.
- No new dependency or schema migration by default.
- AppKit/WebKit boundaries remain at their currently allowed files.
- Rollback is child-by-child through reviewable commits; no history rewrite.

## Evidence Model

Every child produces tests, build/secret evidence, isolated native screenshots,
same-state target comparisons, documentation updates, one commit, and archive
metadata. The final child validates their composition rather than assuming green
child checks prove the parent goal.
