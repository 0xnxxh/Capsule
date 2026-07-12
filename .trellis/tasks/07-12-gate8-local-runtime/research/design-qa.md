# Local Runtime Design QA

status: PASS
date: 2026-07-13

## Comparison set

- Resource source: `docs/design/prototype/evidence/local-containers-light-zh-1440.png`
- Resource native: `native-local-containers-light-zh-1440x900-final.jpeg`
- Drawer source: `docs/design/prototype/evidence/runtime-drawer-dark-en-760.png`
- Drawer native: `native-runtime-drawer-dark-en-760x600-final.jpeg`
- Review source: `docs/design/prototype/evidence/destructive-review.png`
- Review native: `native-destructive-review-dark-en-1440x1024-final.jpeg`
- Review confirmed: `native-destructive-review-confirmed-dark-en.jpeg`
- Last-Known native: `native-last-known-light-zh-1180x760.jpeg`

The reference and native image for each primary comparison were inspected in the
same conversation at the same requested viewport and state. LaunchServices can
relaunch a signed bundle instead of preserving a directly spawned child process;
final packaged captures therefore used temporary `launchctl setenv` values plus
`open -na`, then immediately removed the launch environment.

## Closed findings

- P1: direct packaged-binary launch was replaced by LaunchServices, which dropped
  visual-fixture environment and showed live service truth. Fixed in the QA
  procedure by launching the unique signed bundle through `open` with a temporary
  launch environment; production code remains unchanged.
- P2: container CPU displayed raw cumulative microseconds under an ambiguous CPU
  heading. Fixed by labeling and formatting the counter as cumulative CPU time;
  a single observation is not misrepresented as utilization percent.
- P2: fixed-height destructive review could exceed a short window. Fixed by using
  min/ideal/max sizing so the existing `CapsuleModal` body scroll remains reachable.
- P2: bootstrap diagnostics added while investigating the LaunchServices instance
  mismatch were removed. Visual fixture injection is one explicit App startup
  boundary and never replaces production refresh behavior.

## Final verdict

The native workbench matches the selected prototype hierarchy and density while
preserving stronger typed runtime provenance, Last-Known evidence, and exact plan
details. Narrow drawer focus starts on Close; elevated review requires both
acknowledgements before execution enables. No open P0/P1/P2 remains in Local
Runtime child scope.
