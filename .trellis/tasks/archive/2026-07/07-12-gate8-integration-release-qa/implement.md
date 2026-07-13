# Integration and Release QA Implementation Plan

1. Inventory parent/child requirements and build the evidence matrix.
2. Run full unit, controlled integration, benchmark, secret, package, plist,
   codesign, isolated launch, and packaged smoke commands.
3. Execute theme/language/size/state/accessibility/keyboard/focus/motion/text-scale
   native checks and capture same-state target comparisons.
4. File and fix every P0-P2 in the owning child scope; rerun affected and full
   gates after each fix set.
5. Audit Gate 0-7 invariants and four execution boundaries from current evidence.
6. Converge design/product/architecture/security/QA/PLAN/TASKS status, update the
   graph, commit integration evidence, archive this child, then audit/commit/
   archive the parent.
