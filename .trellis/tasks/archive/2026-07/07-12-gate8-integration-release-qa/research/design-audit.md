# Gate 8 Combined Design Audit

Status: PASS after one P2 consistency fix
Date: 2026-07-13
Mode: UX + accessibility audit

## Scope

The current packaged Capsule app was inspected with Computer Use against the
validated Precision Workbench prototype. This audit covers the primary Host,
Remote Docker, Local Runtime, Settings, 200% text, and destructive-review flow.
All native captures use isolated `CAPSULE_DATA_DIR` fixtures and do not connect
to a real Host or mutate an uncontrolled runtime.

## Steps

1. Host overview — Healthy. The narrow shell preserves Host identity, tabs,
   current/stale truth semantics, scroll reachability, and compact actions.
   The corresponding prototype/native information hierarchy remains aligned.
2. Remote Docker resource workbench — Healthy. The prototype and native
   760x600 captures preserve scope controls, sampled truth, table hierarchy,
   overlay inspector, close action, and visible Host binding. Native adds typed
   version/capability and destructive actions without creating a second truth.
3. Local Runtime navigation and resources — Healthy. The prototype drawer and
   native resource state preserve the nine-section information architecture,
   scrim/close model, current truth, and localized resource hierarchy.
4. Settings — Healthy. General/Security/Local Data/Terminal navigation and real
   controls remain reachable at 760x600. Fixed contracts are informational, not
   simulated toggles.
5. 200% text scaling — Healthy. The current packaged gallery remains readable
   and vertically scrollable at 760x650; actions, fields, state surfaces, and
   modal footer remain reachable without window-level horizontal overflow.
6. Destructive review — Healthy after fix. Host/target/baseline, affected
   objects, dependencies, flags, irreversibility, recovery guidance, two
   acknowledgements, Cancel, and disabled Execute remain visible and reachable.
   The final recapture is `06c-destructive-review-native-final-dark-en-760x600.jpg`.

## Closed finding

- P2: modal scrims were visually duplicated in Snippets, Audit, Settings,
  Terminal, Vault restore, Remote Docker mutation, Local Runtime action, and
  runtime update flows. They matched visually but did not have one explicit
  shared component contract. `CapsuleModalScrim` now owns theme, opacity,
  safe-area coverage, shadow, padding, and stable identifier. Focusable modal
  content and each flow's Escape/default/cancel behavior remain unchanged.

## Accessibility evidence

- Current AX captures expose localized labels and stable identifiers for shell,
  Host tabs, Docker workbench/inspector, Local Runtime, Settings, review, and
  200% gallery states.
- Drawer/review backgrounds are hidden from the accessibility subtree and hit
  testing while overlays are active; close/cancel paths remain visible.
- `Command-K`, `Command-R`, `Command-.`, Escape, table selection, and modal
  default/cancel shortcuts are covered by source-policy and presentation tests.
- `CapsuleButtonStyle` disables pressed-scale animation under
  `accessibilityReduceMotion`; high-contrast palette resolution and 200% text
  projection have direct tests.

## Evidence limits

Screenshots prove reflow, visible hierarchy, reachable actions, contrast risk,
and overlay isolation symptoms; they cannot alone prove full VoiceOver rotor or
macOS accessibility compliance. AX trees, keyboard interaction, source-policy
tests, and current packaged interaction supplement the screenshots. System mode
was not tested by changing the user's macOS appearance setting; its real-time
contract is proven by the nil preferred-color override, SwiftUI dynamic
`colorScheme`, high-contrast resolution, and live Terminal theme update without
session replacement.

## Verdict

No unresolved P0, P1, or P2 remains in the audited Gate 8 flow.
