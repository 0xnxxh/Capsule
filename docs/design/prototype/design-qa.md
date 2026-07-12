# Design QA — Capsule Precision Workbench

source visual truth path: `docs/design/prototype/evidence/reference-direction-1.png`

implementation URL: `http://localhost:4173/`

implementation screenshot path: `docs/design/prototype/evidence/overview-dark-en-1440.png`

viewport: `1440 × 900` primary; `1180 × 760`, `960 × 760`, `760 × 600`, `760 × 480` responsive coverage

state: Dark / English / Hosts / Overview primary comparison; additional Light / Chinese / Docker / Settings / Local Runtime / review modal / drawer states checked

## Full-view comparison evidence

- `docs/design/prototype/evidence/source-vs-overview.png`
- The implementation preserves the selected direction's three-region composition, cool dark palette, low-radius surfaces, fine separators, mint status color, compact navigation, dense data hierarchy, and infrastructure-tool character.
- Intentional product adaptation: the reference's generic infrastructure dashboard is mapped to Capsule's Host rail, SSH truth, Docker, command review, terminal, Vault, and audit domains.

## Focused evidence

- Docker inspector and responsive table behavior were verified in the browser interaction run; only the final curated evidence set is committed.
- Command review: `docs/design/prototype/evidence/command-review.png`.
- Destructive review: `docs/design/prototype/evidence/destructive-review.png`.
- Light / Chinese local resources: `docs/design/prototype/evidence/local-containers-light-zh-1440.png`.
- Host and Local Runtime drawers: `docs/design/prototype/evidence/host-drawer-dark-en-760.png`, `docs/design/prototype/evidence/runtime-drawer-dark-en-760.png`.
- Responsive overview was verified at 1180×760, 960×760, 760×600, and 760×480; the final side-by-side and narrow drawer evidence are committed.

Focused comparisons were used for dense table, inspector, modal, locale, and responsive states because their typography and interaction hierarchy are too small to judge reliably in the full-view comparison alone.

## Required fidelity surfaces

### Fonts and typography

- Uses local macOS system font stack and SF Mono-compatible mono stack; no network font dependency remains.
- Hierarchy remains close to the selected direction: compact title, small uppercase eyebrow, dense table metadata, mono identity values.
- Product framework raises critical metadata and table text from the initial 8–10px prototype values; core final evidence uses 10–13px body/metadata with 15–20px hierarchy.
- Product metadata text is at least 10px except the non-content keyboard hint and compact status pill. Dark and Light tertiary tokens were raised to approximately AA contrast for small content text.

### Spacing and layout rhythm

- 216/304/content desktop shell matches the source direction's proportions.
- 4/8/12/16/20/24 rhythm, 4–10px radii, 1px borders, and sparse elevation remain consistent.
- Desktop, compact, narrow, and short-window checks show no document-level horizontal overflow.
- Narrow drawers now include scrim, close action, Escape handling, and an explicit overlay hierarchy.

### Colors and tokens

- Dark implementation closely matches the selected direction's cool charcoal background and restrained green accent.
- Light palette is independently specified instead of inverting the dark palette.
- Healthy, warning, danger, info, selected, focus, disabled, and stale/failure semantics use distinct tokens.

### Image quality and asset fidelity

- The visual target is interface-only and contains no product photography or illustration to reproduce.
- All icons use the Phosphor icon library in the prototype; no emoji, custom inline SVG, CSS illustration, or placeholder imagery is used.
- Theme preview miniatures are functional control previews, not substitutes for a source image asset.

### Copy and content

- Copy is Capsule-specific and grounded in Host, Vault, SSH, Docker, Apple container, Audit, immutable request, and runtime truth concepts.
- Core English and Simplified Chinese UI surfaces are localized, including Local Runtime activities and Snippet names/environments; raw commands, paths, host names, IDs, and stable event identifiers remain untranslated by design.
- Resource pages now show a coherent list from the same mock snapshot as Dashboard counts instead of a contradictory empty state.

## Primary interactions tested

- Top-level navigation: Hosts, Local Runtime, Command Snippets, Audit Log, Settings.
- Host tabs: Overview, Docker, Commands, Terminal, Audit.
- Host selection and narrow Host drawer open/close.
- Docker resource switch, row selection, inspector close/reopen, destructive review.
- Remote Command review toggle, disabled/enabled confirmation, success toast.
- Terminal disconnect/reconnect and safety/handoff surfaces.
- Settings section navigation, System/Light/Dark, English/简体中文.
- Local Runtime navigation, resource empty/filter state, System, History, Diagnostics.
- Add Host, Vault, Snippet, Run Container, Run Local Container, Host Actions modals.
- Escape close, Cmd/Ctrl-K Host search focus, reduced-motion rule presence.

## Console and build checks

- `npm run build`: passed after final changes.
- Browser console warnings/errors: none in final check.
- Document-level overflow: none at 1440×900, 1180×760, 960×760, 760×600, and 760×480.

## Comparison history

### Iteration 1

Earlier findings:

- P1: Chinese localization was incomplete in Settings, Local Runtime, command review, audit, and modals.
- P1: icon-only narrow Host tabs lost accessible names.
- P1: narrow Host and Local Runtime navigation overlays had no scrim or visible close model.
- P1: Local Runtime Dashboard showed resource counts while the resource page said no resources existed.
- P2: toast had no live-region semantics.
- P2: online Google Fonts could change metrics offline.
- P2: several critical labels were too small and common controls were only 34/37px.

Fixes made:

- Localized core navigation, Settings, Docker, Commands, Terminal, Runtime, Audit, security and review surfaces.
- Added explicit `aria-label` to icon-only tabs and buttons.
- Added responsive scrims, close controls, Escape handling, and drawer evidence.
- Added focus cycling, focus return, and background `inert` isolation for modal, drawer, and compact inspector overlays.
- Replaced the Local Runtime contradictory empty state with a visible container list, search/filter toolbar, and shared snapshot counts.
- Added `role=status` and `aria-live=polite` to toast.
- Removed online font import; changed to local system/SF Mono stack.
- Raised common controls to 36px, navigation rows to 40px, segmented controls to 34px, and core table/metric/activity/modal metadata sizes; raised tertiary contrast in both themes.

Post-fix evidence:

- `docs/design/prototype/evidence/host-drawer-dark-en-760.png`
- `docs/design/prototype/evidence/runtime-drawer-dark-en-760.png`
- `docs/design/prototype/evidence/local-containers-light-zh-1440.png`
- `docs/design/prototype/evidence/overview-dark-en-1440.png`

## Findings

No actionable P0, P1, or P2 visual/design findings remain in the HTML/CSS prototype.

## Follow-up polish

- P3: validate the compact keyboard hint and status pill at native SwiftUI point sizing and 200% text scaling.
- P3: replace mock data with one coherent fixture snapshot when converting the prototype into automated visual regression tests.

## Final result

final result: passed
