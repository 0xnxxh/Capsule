# Plan: Hostlight Documentation Readiness and Roadmap
_Locked via grill-with-docs — by Codex + user. Terms per CONTEXT.md._

## Goal

Turn the existing Hostlight PRD, design guide, and competitor analysis into a documentation readiness assessment and development roadmap that confirms the product direction, identifies build-blocking gaps, and gives product, design, and engineering a shared path from discovery to MVP implementation without changing the current source documents.

## Approach

1. Preserve the existing documents as source evidence:
   - `docs/hostlight-prd.md` remains the product requirement draft.
   - `docs/hostlight-design.md` remains the UI and interaction design guide.
   - `docs/hostlight-competitor-analysis.md` remains the market and positioning evidence.
2. Add `docs/CONTEXT.md` as the canonical glossary for Hostlight terms, keeping it free of implementation details.
3. Add `docs/hostlight-product-development-structure.md` as the development documentation roadmap and readiness map.
4. In that structure, include:
   - Product reasonableness verdict.
   - PRD completeness assessment.
   - Design completeness assessment.
   - Required document tree and blocking document gates.
   - Per-document ownership, purpose, inputs, and completion criteria.
   - MVP-0 and post-MVP-0 milestone sequencing.
   - Cross-cutting safety, privacy, audit, and platform constraints.
   - Acceptance and release evidence matrix requirements.
5. Keep risky or unresolved topics explicit:
   - P0 scope is broad and should be split into MVP-0, feature, and hardening milestones.
   - Direct-download is the only scoped MVP release target; App Store behavior requires a separate non-blocking capability matrix.
   - SSH/SFTP/Docker library choice needs engineering spike documentation.
   - Terminal embedding and byte-accurate SFTP resume should not block the first proof of value.

## Key Decisions & Tradeoffs

- Hostlight remains SSH-first and agentless for MVP because existing documents position SSH as the trust channel and explicitly exclude remote agents and Docker TCP exposure.
- The documentation structure separates product narrative from engineering specifications so the PRD can stay readable while implementation details live in feature specs, state machines, and test plans.
- P0 is treated as product intent, not one engineering milestone; MVP-0 should be Host CRUD, SSH connection, Known Host Verification, read-only Host Snapshot collection, Last-Known View, and Audit Records. Docker Actions, SFTP queue depth, Command Snippets, and Terminal depth move behind explicit gates.
- No ADR is created yet because the current task is documentation structure. ADRs should be created later when implementation choices such as SSH/SFTP library, local database/encryption shape, and distribution channel are locked.

## Risks / Open Questions

- The competitor analysis cites current external product claims; those should be periodically revalidated before investor, launch, or pricing use.
- The PRD has measurable success metrics but no instrumentation plan; a privacy-preserving local/opt-in analytics strategy must be written before beta.
- The data model is conceptual and lacks persistence schema, retention policy, encryption boundaries, and migration rules.
- Command risk levels, environment restrictions, and confirmation UX need a formal policy before implementation.
- SFTP pause/resume and 1GB transfer recovery may be library-dependent and need a technical spike before they can remain release-blocking.

## Out of Scope

- No application code changes.
- No implementation technology selection beyond documenting required decision points.
- No replacement of the existing PRD, design guide, or competitor analysis.
- No App Store submission plan, trademark filing, pricing model, or go-to-market plan. App Store behavior is tracked only as a future capability matrix.
