# Gate 8 Design Foundation Design QA

source visual truth path:
`.trellis/tasks/07-12-gate8-design-foundation/research/prototype-settings-dark-en-1220x760.png`

implementation screenshot path:
`.trellis/tasks/07-12-gate8-design-foundation/research/native-settings-foundation-dark-en-1220x760-final.png`

viewport: 1220 x 760

state: Settings / Dark / English / isolated empty data directory

## Full-view comparison evidence

The source and implementation were opened together in one comparison input at the
same viewport, theme, locale, and Settings state. The implementation carries the
source's compact dark workbench treatment, mint primary action, semantic segmented
selection, thin borders, and left-aligned dense settings hierarchy. The implementation
intentionally retains the pre-responsive three-pane application shell; replacing that
shell and completing the source's Settings subnavigation belong to the later Responsive
Shell and Tools & Settings children.

## Focused region comparison evidence

The Settings header, Appearance segmented control, Language segmented control, panel
padding, text hierarchy, border contrast, and primary button were readable in the
full-size comparison, so a separate crop was not required. The component gallery was
also inspected at 760 x 600, the macOS short-window minimum of 760 x 508, and a 200%
Dynamic Type fixture to cover the shared controls that are not all visible in Settings.

## Findings

- [P2] Initial proof-surface type density was larger than the reference.
  Location: `CapsuleTypography` and Settings foundation panels.
  Evidence: the first native capture used default semantic body sizing, producing
  visibly larger row copy than the compact source.
  Impact: fewer settings fit above the fold and the workbench hierarchy felt softer.
  Fix: moved the foundation to explicit semantic system text styles, retaining Dynamic
  Type scaling while matching the compact hierarchy; recaptured the implementation.

No actionable P0/P1/P2 remains within the Design Foundation child. The source's
two-column Settings information architecture, collapsed app navigation, and final
feature copy are explicitly owned by later children and are not treated as a pass for
those scopes.

## Required fidelity surfaces

- Fonts and typography: semantic system fonts, compact hierarchy, monospaced identity
  values, and 200% Dynamic Type proof are present; no fixed-size body copy remains in
  foundation tokens.
- Spacing and layout rhythm: 20 pt page/panel rhythm, 36 pt controls, 42 pt table rows,
  and thin semantic borders remain consistent; 760-width gallery has no horizontal
  window overflow.
- Colors and visual tokens: dark/light application, panel, raised, border, text, accent,
  warning, danger, info, focus, selection, and disabled roles are centralized and used
  by proof surfaces.
- Image quality and asset fidelity: the target and implementation use SF Symbols and
  native controls only; there are no raster hero assets, placeholder images, handcrafted
  SVGs, or code-drawn substitutes to compare.
- Copy and content: new foundation and Settings proof copy resolves from the English /
  `zh-Hans` String Catalog; language changes are immediate in the same process.
- Accessibility and behavior: icon-only controls have accessible labels/help/IDs,
  segmented selection is exposed, reduced-motion press animation is handled, and the
  short-window modal footer remains reachable through scrolling.

## Comparison history

1. Initial comparison found the P2 typography-density issue.
2. `CapsuleTypography` was revised to scalable semantic system text styles and the
   Settings implementation was rebuilt/repackaged.
3. Post-fix evidence is the implementation screenshot named above. No remaining
   foundation-scope P0/P1/P2 was found.

final result: passed
