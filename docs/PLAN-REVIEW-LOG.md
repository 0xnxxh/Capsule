# Plan Review Log: Hostlight Product Development Documentation

Act 1 (grill-with-docs) complete — plan locked, CONTEXT.md updated. MAX_ROUNDS=5.

## Round 0 — Evidence Summary

- Existing documents found: `docs/hostlight-prd.md`, `docs/hostlight-design.md`, `docs/hostlight-competitor-analysis.md`.
- No pre-existing `docs/CONTEXT.md`, `docs/CONTEXT-MAP.md`, or ADR files were found.
- This repository currently contains documentation only; no application source code was found within the project root scan.
- The requested output is a development documentation structure and assessment, not code implementation.

## Round 1 — Codex

Findings:

1. Deliverable wording overstated readiness by calling the output a complete development-ready structure while the structure itself listed build-blocking specs as missing.
2. MVP still contained too many hard systems: auth, known hosts, status probes, Docker Actions, SFTP queueing, Command Snippets, terminal depth, encrypted storage, and audit.
3. Distribution assumptions mixed direct-download MVP with App Store-specific scope splits.
4. Security policy was named but not specified, despite MVP requiring credentials and Remote Actions.
5. Privacy metrics conflicted with local-first promises because activation, retention, and value behavior had no safe measurement spec.
6. Domain language around Workspace and team was inconsistent.
7. The conceptual Host data model included `jumpHostId` while Jump host / ProxyJump / bastion is P1.
8. SFTP release standards assumed pause/resume and failure recovery behavior that may be library-dependent.
9. Terminal depth could still block MVP despite the roadmap warning.
10. Acceptance criteria were too shallow for dangerous workflows.

VERDICT: REVISE

### Codex Response

- Renamed the plan and main deliverable to a documentation readiness assessment and development roadmap instead of claiming development-ready completeness.
- Added an explicit MVP-0 scope: direct-download macOS app, Host CRUD, SSH connection, Known Host Verification, read-only Host Snapshot collection, Last-Known View, local storage, and Audit Records.
- Moved Docker Actions, SFTP Transfer Jobs, Command Snippets, embedded Terminal depth, byte-accurate SFTP resume, and App Store behavior behind explicit feature gates.
- Clarified that "team" is allowed as persona/business context while Workspace remains the product object until a future Team/Vault model exists.
- Added blocking security and privacy documentation gates before implementation or beta telemetry.
- Marked `jumpHostId` as future nullable metadata excluded from MVP-0 UI, validation, import, and tests.
- Added a Remote Action spec template covering preview, confirmation, timeout, cancellation, audit fields, redaction, logs, and acceptance tests.

## Round 2 — Codex

Findings:

1. MVP-0 includes read-only Host Snapshot probes, but probe safety and privacy were under-specified even though probes execute remote commands and may expose hostnames, paths, process names, versions, usernames, or errors.
2. MVP-0 Audit Record wording did not define whether successful probes are audited or only failures.
3. `security/02-command-risk-policy.md` was required before any Remote Action, but MVP-0 blocking docs omitted it while MVP-0 still runs read-only probe commands.
4. Release gates still mixed MVP-0, post-MVP-0, and full PRD P0 wording.

VERDICT: REVISE

### Codex Response

- Added probe privacy and safety requirements to the roadmap, including allowlisted commands, forbidden command categories, captured fields, raw-output retention, redaction, timeout, parser fixtures, unknown-state behavior, and audit fields.
- Defined exact MVP-0 Audit Record types: connection attempt, authentication failure, Known Host Verification accept/reject/change, probe start/success/failure, Last-Known View access, and Credential Reference lifecycle.
- Clarified that `security/02-command-risk-policy.md` applies to user-triggered Docker Actions and Command Snippets, while read-only status probes use `engineering/04-probe-command-contracts.md` plus `security/00-threat-model.md`.
- Split release gates into Before MVP-0 implementation, Before post-MVP-0 feature implementation, Before MVP-0 release, Before post-MVP-0 feature release, and Before full PRD P0 release.

## Round 3 — Codex

Findings:

1. MVP-0 still lacked `engineering/02-ssh-sftp-library-spike.md` as a blocking gate, even though MVP-0 depends on SSH connection, Known Host Verification, credential/auth modes, keepalive, and cancellation behavior.
2. `docs/CONTEXT.md` defined Audit Record too narrowly and did not cover trust decisions, Host Snapshot probe lifecycle, Last-Known View access, or Credential Reference lifecycle.
3. Remote Action terminology was inconsistent because the roadmap called status probes a read-only Remote Action profile while `docs/CONTEXT.md` defined Remote Action around state change or user-selected data retrieval.

VERDICT: REVISE

### Codex Response

- Added `engineering/02-ssh-sftp-library-spike.md` to MVP-0 blocking docs and backlog.
- Expanded `docs/CONTEXT.md` Audit Record to cover connection, trust decision, Remote Probe lifecycle, Last-Known View access, Credential Reference lifecycle, Remote Action, Docker Action, Transfer Job, and Command Run.
- Added `Remote Probe` as a separate glossary term and changed the roadmap to treat Host Snapshot probes as Remote Probes rather than Remote Action profiles.

## Round 4 — Codex

Findings:

- No new material blocker. Prior findings are closed.

VERDICT: APPROVED
