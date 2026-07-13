# Decision entry format

Capsule keeps durable decisions in `docs/engineering/01-decisions.md`. Do not create
`docs/adr/` or one file per decision.

Use one concise section:

```md
## D<next number> <short title>

**决定**：<what was chosen>

**理由**：<why this trade-off was chosen>

**重新评估**：<conditions that require revisiting it>
```

Record a decision only when all are true:

1. It is expensive to reverse.
2. A future reader would find it surprising without context.
3. Real alternatives existed and the choice has a specific rationale.

Before appending, search the consolidated file for an existing decision to revise.
Keep implementation detail in code/tests and glossary terms in `docs/CONTEXT.md`.
