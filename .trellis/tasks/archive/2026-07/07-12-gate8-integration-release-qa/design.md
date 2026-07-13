# Integration and Release QA Design

- Use a fixed evidence matrix keyed by surface, state, size, theme, language,
  input path, and expected truth contract.
- Automated tests prove behavior and source policies; packaged Computer Use
  proves visible native behavior; same-state comparisons prove design fidelity.
- Controlled fixtures are the only source of remote/runtime mutation evidence.
- Every final claim links to current code/test/log/screenshot/document evidence;
  indirect or missing proof is treated as incomplete.
- P0-P2 findings block completion and require same-size recapture. P3 is recorded
  but does not hide a functional or accessibility defect.

Documentation status changes occur only after the entire matrix passes.
