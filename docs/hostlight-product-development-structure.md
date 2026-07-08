# Hostlight Documentation Readiness Assessment and Development Roadmap

Date: 2026-07-08  
Status: Draft v0.1  
Source documents:

- `docs/hostlight-prd.md`
- `docs/hostlight-design.md`
- `docs/hostlight-competitor-analysis.md`
- `docs/CONTEXT.md`

## 1. Executive Verdict

Hostlight's product direction is reasonable and internally consistent: the current documents define a macOS-native SSH server workspace that makes post-login tasks visible and actionable through Host health, Docker, SFTP, Command Snippets, Terminal access, and Audit Records.

The direction should proceed, but the current PRD is not yet complete enough for direct engineering execution. It describes the right product surface, but it still needs feature-level specifications, state machines, security policies, platform capability boundaries, persistence rules, and release evidence before development can be planned safely. This document is the readiness assessment and documentation roadmap; it is not a claim that all development specifications already exist.

### Confidence

Medium-high for product opportunity, based on the PRD positioning, competitor comparison, and matching design principles.

Medium for full P0 feasibility, because the P0 surface spans several hard implementation areas: SSH authentication, known host verification, local secret storage, SFTP queueing, Docker command execution, status probing, terminal embedding, and local auditing.

High for a smaller MVP-0 feasibility if the first build is limited to direct-download distribution, Host CRUD, SSH connection, Known Host Verification, read-only Host Snapshot collection, Last-Known View, local storage, and Audit Records.

## 2. Evidence-Based Assessment

### 2.1 Requirement Reasonableness

Reasonable:

- The PRD defines a clear market gap: terminal tools are strong at shells, SSH managers are strong at connection assets, and monitoring tools are strong at status, but the daily workflow after SSH login remains fragmented.
- The competitor analysis supports the core bet that Hosts, status, Docker, SFTP, snippets, and audit belong together in one workspace.
- The non-goals are healthy: no remote agent, no Prometheus replacement, no Docker TCP API by default, no Portainer replacement, no Windows Server management in MVP.
- The design guide matches the product type: dense macOS utility, no marketing first screen, stable three-column layout, status-first visual language, and explicit remote-action states.

Needs tightening:

- P0 is too broad to treat as a single build milestone.
- "Host configuration local encrypted storage" is not specific enough for implementation.
- Command risk levels are named but not defined.
- Audit Records are required, but retention, redaction, export, and tamper expectations are undefined.
- Success metrics exist, but the product also says no server address, username, or command output should be uploaded unless sync is explicitly enabled. The measurement plan must reconcile those constraints.
- Terminal support may be valuable, but it should not block the first useful workspace loop.
- Direct-download should be the only scoped MVP release target. Mac App Store behavior should be documented as a capability matrix and must not create P0 acceptance dependencies.
- `jumpHostId` appears in the conceptual Host model while Jump host / ProxyJump / bastion is P1. Treat it as future nullable metadata excluded from MVP-0 UI, validation, import, and tests.
- SFTP pause/resume and 1GB failure recovery should be split into basic Transfer Job support and spike-gated byte-accurate resume after reconnect.
- Read-only status probes are Remote Probes. They still execute remote commands and need explicit safety and privacy rules for allowed commands, captured fields, raw output retention, and redaction.

### 2.2 PRD Completeness

Current strengths:

- Clear positioning and target users.
- P0/P1/P2 scope split.
- User stories for overview, Docker, SFTP, and Command Snippets.
- Conceptual data model.
- Explicit risks and MVP release standards.

Missing for development:

- Feature-level acceptance criteria for Host management, authentication, known host verification, audit, terminal, offline behavior, imports, settings, and local storage.
- State machines for Host connection, Host Snapshot collection, Transfer Job, Command Run, Docker Action, and Known Host Verification.
- Security and privacy requirements that define what is stored, encrypted, redacted, uploaded, retained, and deleted.
- Platform capability matrix for direct distribution versus Mac App Store distribution.
- Error taxonomy for DNS, TCP, SSH handshake, authentication, known_hosts, SFTP, Docker permission, command timeout, and probe failures.
- Performance budgets for startup, refresh concurrency, row rendering, transfer queue updates, and command output rendering.
- Test and release evidence matrix.
- A reduced MVP-0 scope that prevents the first build from depending on Docker Actions, SFTP queue depth, Command Snippets, and embedded Terminal depth.

### 2.3 Design Completeness

Current strengths:

- Clear visual theme, color roles, typography, layout, component styling, interaction rules, and error state guidance.
- First screen is a real workbench rather than a marketing page.
- Strong alignment between product modules and visual semantics: blue for Files/SFTP, purple for Command Snippets, cyan for Docker, red for danger.
- Concrete layout constraints such as sidebar width, Host row height, minimum window size, and stable UI height.

Missing for development:

- Detailed screen specs for Add Host, Edit Host, Import SSH Config, credentials, known host warning, Settings, Audit Log, command variable entry, command confirmation, SFTP conflict modal, and transfer queue.
- Component inventory with properties, states, keyboard behavior, accessibility labels, and disabled/loading/error variants.
- Empty-state copy and error message catalog.
- Accessibility requirements for contrast, keyboard navigation, focus rings, VoiceOver labels, and reduced motion.
- Design QA checklist tied to the release evidence matrix.

## 3. Scoped MVP Recommendation

The PRD's P0 list is a valid product aspiration, but it should not be treated as one implementation release. Use the following scope boundaries for development planning.

### MVP-0: Safe Host Visibility

Release target:

- Direct-download macOS app only.
- No Mac App Store acceptance dependency.
- No sync, team features, Jump host, Port forwarding, Docker destructive actions, or bulk command execution.

Included:

- Host CRUD with Group, Tag, Environment, and default remote path metadata.
- Credential References stored through macOS Keychain or approved local credential access.
- SSH key, password, passphrase, and ssh-agent support only if confirmed by the SSH library spike.
- Known Host Verification for first use and changed keys.
- Read-only Host Snapshot collection for Linux using safe probes, with unknown states instead of silent fallback.
- Last-Known View when offline.
- Audit Records for connection attempts, authentication failures, Known Host Verification accept/reject/change decisions, probe start/success/failure, Last-Known View access, and Credential Reference lifecycle events.
- Three-column shell, Host list, Host detail overview, and Settings entry point.

Excluded from MVP-0:

- Docker Actions.
- SFTP Transfer Job queue.
- Command Snippets.
- Embedded Terminal tabs/splits.
- `~/.ssh/config` import if sandbox/file access behavior is not resolved.
- App Store-specific behavior.

Exit criteria:

- A user can add two Hosts, verify SSH trust, connect, collect read-only status, identify an unhealthy Host in under 10 seconds, disconnect, reopen offline, and inspect local Audit Records.
- No credential, server address, username, command output, or remote path is uploaded.
- All MVP-0 storage, audit, security, and error behavior is specified before implementation.

### Post-MVP-0 Feature Gates

Each later feature can start only after its security policy, feature spec, command/operation contract, design states, and QA acceptance matrix exist.

| Gate | Feature | Must be specified before build |
|---|---|---|
| Gate 1 | Docker Actions | Command preview, timeouts, permissions, non-destructive action set, audit fields, and redaction. |
| Gate 2 | Basic SFTP | Browse, upload, download, cancel, retry, conflict resolution, path safety, and audit fields. |
| Gate 3 | SFTP Resume | Library-proven byte-accurate resume after pause, reconnect, and app restart. |
| Gate 4 | Command Snippets | Variables, risk levels, environment restrictions, confirmation, cancellation, output retention, and audit fields. |
| Gate 5 | Terminal | External handoff first; embedded terminal depth only after the terminal spike proves tabs, splits, rendering, paste safety, and keepalive. |
| Gate 6 | App Store | Capability matrix for sandboxed file access, ssh-agent, SSH config import, local shell, known_hosts, and user consent flows. |

## 4. Recommended Documentation Tree

```text
/
└── docs/
    ├── hostlight-prd.md
    ├── hostlight-design.md
    ├── hostlight-competitor-analysis.md
    ├── hostlight-product-development-structure.md
    ├── CONTEXT.md
    ├── PLAN.md
    ├── PLAN-REVIEW-LOG.md
    ├── product/
    │   ├── 00-product-brief.md
    │   ├── 01-personas-and-use-cases.md
    │   ├── 02-mvp-scope-and-milestones.md
    │   ├── 03-success-metrics-and-privacy-measurement.md
    │   ├── 04-non-goals-and-scope-boundaries.md
    │   └── 05-release-criteria.md
    ├── specs/
    │   ├── 00-cross-cutting-requirements.md
    │   ├── 01-host-management.md
    │   ├── 02-ssh-authentication-and-known-hosts.md
    │   ├── 03-host-snapshots-and-status-probes.md
    │   ├── 04-docker-management.md
    │   ├── 05-sftp-files-and-transfer-queue.md
    │   ├── 06-command-snippets-and-command-runs.md
    │   ├── 07-terminal-workflow.md
    │   ├── 08-audit-log.md
    │   ├── 09-settings-and-preferences.md
    │   └── 10-import-ssh-config.md
    ├── design/
    │   ├── 00-design-system.md
    │   ├── 01-navigation-and-layout.md
    │   ├── 02-screen-specs.md
    │   ├── 03-component-states.md
    │   ├── 04-empty-error-and-confirmation-copy.md
    │   └── 05-accessibility-and-keyboard.md
    ├── engineering/
    │   ├── 00-architecture-overview.md
    │   ├── 01-local-data-and-encryption.md
    │   ├── 02-ssh-sftp-library-spike.md
    │   ├── 03-terminal-component-spike.md
    │   ├── 04-probe-command-contracts.md
    │   ├── 05-docker-command-contracts.md
    │   ├── 06-background-refresh-and-concurrency.md
    │   ├── 07-error-taxonomy.md
    │   ├── 08-observability-and-local-logs.md
    │   └── 09-distribution-capability-matrix.md
    ├── security/
    │   ├── 00-threat-model.md
    │   ├── 01-credential-storage-policy.md
    │   ├── 02-command-risk-policy.md
    │   ├── 03-docker-permission-policy.md
    │   ├── 04-file-transfer-safety-policy.md
    │   ├── 05-audit-retention-and-redaction.md
    │   └── 06-privacy-and-sync-policy.md
    ├── qa/
    │   ├── 00-test-strategy.md
    │   ├── 01-acceptance-matrix.md
    │   ├── 02-fixtures-and-test-hosts.md
    │   ├── 03-regression-checklists.md
    │   ├── 04-performance-and-reliability.md
    │   └── 05-release-evidence.md
    └── adr/
        └── README.md
```

## 5. Document Responsibilities

| Document | Owner | Purpose | Completion criteria |
|---|---|---|---|
| `docs/CONTEXT.md` | Product + Engineering | Canonical product language. | Every feature spec uses these terms consistently. |
| `product/00-product-brief.md` | Product | One-page product thesis and positioning. | Explains why Hostlight exists and what it will not become. |
| `product/01-personas-and-use-cases.md` | Product | Concrete user scenarios. | Covers independent developer, homelab user, small-team engineer, and lightweight SRE. |
| `product/02-mvp-scope-and-milestones.md` | Product + Engineering | Convert P0 intent into MVP-0 and post-MVP-0 feature gates. | MVP-0 has a demoable outcome, explicit exclusions, and no dependency on gated features. |
| `product/03-success-metrics-and-privacy-measurement.md` | Product + Security | Define measurable outcomes without violating local-first privacy. | Every success metric has event name, excluded fields, opt-in status, retention, export/delete behavior, and identity strategy. |
| `product/04-non-goals-and-scope-boundaries.md` | Product | Preserve focus. | Explicitly rejects monitoring replacement, remote agents, Docker TCP default, Portainer replacement, and Windows Server MVP support. |
| `product/05-release-criteria.md` | Product + QA | Define launch gate. | Maps every MVP release standard to test evidence. |
| `specs/00-cross-cutting-requirements.md` | Product + Engineering | Shared behavior across all features. | Covers loading, cancellation, confirmation, errors, audit, offline, retries, and the Remote Action spec template. |
| `specs/01-host-management.md` | Product + Engineering | Host CRUD, grouping, tags, environments, default paths. | Includes validation, duplicate handling, delete behavior, and import interactions. |
| `specs/02-ssh-authentication-and-known-hosts.md` | Engineering + Security | SSH identity, credentials, passphrases, agent use, host key trust. | Defines first-use, changed-key, auth failure, and passphrase flows. |
| `specs/03-host-snapshots-and-status-probes.md` | Engineering | Host Snapshot collection and Last-Known View. | Defines probe commands, parsing, unknown metrics, refresh intervals, and offline behavior. |
| `specs/04-docker-management.md` | Product + Engineering + Security | Docker list, logs, inspect, start, stop, restart, pause, unpause. | Defines command previews, permission errors, post-action refresh, and excluded destructive actions. |
| `specs/05-sftp-files-and-transfer-queue.md` | Product + Engineering | Dual-pane file browsing and Transfer Jobs. | Defines queue states, conflict resolution, retry, cancellation, progress, and separates basic transfer from spike-gated resume after reconnect. |
| `specs/06-command-snippets-and-command-runs.md` | Product + Security | Snippet templates, variables, risk levels, output blocks. | Defines variable validation, timeout, cancellation, rerun, saving, and audit. |
| `specs/07-terminal-workflow.md` | Product + Engineering | External and embedded terminal behavior. | Defines external handoff first, embedded proof-of-concept limits, and post-spike tab/split/paste/reconnect/keepalive depth. |
| `specs/08-audit-log.md` | Product + Security | Audit Record creation, display, filtering, retention, export. | Every Remote Action writes an Audit Record with redaction rules. |
| `specs/09-settings-and-preferences.md` | Product | User preferences. | Covers theme, fonts, refresh intervals, default paths, terminal preference, privacy controls. |
| `specs/10-import-ssh-config.md` | Product + Engineering | Import from local SSH config. | Defines supported directives, unsupported warnings, sandbox limitations, and duplicate merge rules. |
| `design/00-design-system.md` | Design | Tokens, typography, spacing, iconography. | Converts design guide tokens into implementation-ready primitives. |
| `design/01-navigation-and-layout.md` | Design | Three-column navigation and responsive desktop behavior. | Covers sidebar collapse, minimum widths, focus movement, and command palette entry points. |
| `design/02-screen-specs.md` | Design + Product | Screen-by-screen specs. | Every P0 screen has states and primary actions. |
| `design/03-component-states.md` | Design | Component state inventory. | Buttons, Host rows, metrics, Docker rows, file rows, command blocks, modals, and queues have all states. |
| `design/04-empty-error-and-confirmation-copy.md` | Design + Product + Security | User-facing copy for abnormal states. | Every error category has message, cause, and action. |
| `design/05-accessibility-and-keyboard.md` | Design + QA | Keyboard and accessibility requirements. | Covers shortcuts, focus order, VoiceOver labels, contrast, and reduced motion. |
| `engineering/00-architecture-overview.md` | Engineering | Module boundaries and data flow. | Defines local app modules and remote-operation pipeline. |
| `engineering/01-local-data-and-encryption.md` | Engineering + Security | Persistence, encryption, migration, deletion. | Defines where Host metadata, snapshots, audit, output refs, and credential refs live. |
| `engineering/02-ssh-sftp-library-spike.md` | Engineering | Choose SSH/SFTP implementation. | Proves auth modes, known host verification, SFTP queue, keepalive, and cancellation. |
| `engineering/03-terminal-component-spike.md` | Engineering | Choose terminal component path. | Proves rendering, input, copy/paste, split, tabs, and external terminal integration. |
| `engineering/04-probe-command-contracts.md` | Engineering + Security | Status probe command definitions. | Every metric has allowed command, forbidden alternatives, parser contract, captured fields, redaction, raw-output retention rule, OS support, timeout, failure mode, and sample fixture. |
| `engineering/05-docker-command-contracts.md` | Engineering + Security | Docker command definitions. | Every Docker Action has preview, command, timeout, parser, audit fields, and permission behavior. |
| `engineering/06-background-refresh-and-concurrency.md` | Engineering | Refresh scheduling and task cancellation. | Defines concurrency limits, backoff, battery/network behavior, and UI update rules. |
| `engineering/07-error-taxonomy.md` | Engineering + Design | Canonical error classification. | Maps technical failures to user-visible categories and retry choices. |
| `engineering/08-observability-and-local-logs.md` | Engineering + Security | Local diagnostics. | Defines non-secret logs, debug export, and user-controlled sharing. |
| `engineering/09-distribution-capability-matrix.md` | Engineering + Product | Direct distribution vs Mac App Store. | Defines direct-download MVP behavior and non-blocking App Store capability differences for ssh-agent, SSH config import, file access, local shell, and sandbox behavior. |
| `security/00-threat-model.md` | Security + Engineering | Main risks and mitigations. | Covers credential theft, probe privacy, command misuse, Docker privilege, file overwrite, host key spoofing, privacy measurement, and log leakage. |
| `security/01-credential-storage-policy.md` | Security | Credential Reference and Keychain policy. | Defines what secret material can be stored and how it is deleted. |
| `security/02-command-risk-policy.md` | Security + Product | Risk policy for user-triggered Docker Actions and Command Snippets. | Defines risk tiers, environment restrictions, confirmations, and blocked commands if any. Read-only status probes use `engineering/04-probe-command-contracts.md` plus the threat model instead. |
| `security/03-docker-permission-policy.md` | Security | Docker permission expectations. | Explains Docker socket risk and forbids hidden permission escalation. |
| `security/04-file-transfer-safety-policy.md` | Security + Product | Safe SFTP behavior. | Defines conflict resolution, overwrite confirmation, path handling, symlink behavior, and local file access. |
| `security/05-audit-retention-and-redaction.md` | Security + Product | Audit Record handling. | Defines retention, deletion, redaction, export, and sensitive output rules. |
| `security/06-privacy-and-sync-policy.md` | Security + Product | Local-first privacy and optional sync. | Defines what can sync, what must remain local, and explicit consent requirements. |
| `qa/00-test-strategy.md` | QA + Engineering | Test approach. | Covers unit, integration, UI, security, reliability, and manual test layers. |
| `qa/01-acceptance-matrix.md` | QA + Product | Requirement-to-test mapping. | Every P0 requirement has at least one acceptance test. |
| `qa/02-fixtures-and-test-hosts.md` | QA + Engineering | Test environments. | Defines Linux distributions, Docker states, auth modes, network failures, and file fixtures. |
| `qa/03-regression-checklists.md` | QA | Repeatable manual checks. | Covers main workflows before every release candidate. |
| `qa/04-performance-and-reliability.md` | QA + Engineering | Performance gates. | Defines startup, refresh, transfer, command output, and 20-Host stability checks. |
| `qa/05-release-evidence.md` | QA + Product | Final release packet. | Contains links to passing tests, screenshots, risk signoff, and unresolved known issues. |

## 6. MVP Milestone Sequence

### Milestone 0: MVP-0 Safe Host Visibility

Goal: create the direct-download local app shell and safe Host visibility loop without Docker Actions, SFTP queue depth, Command Snippets, or embedded Terminal depth.

Required docs before build:

- `docs/CONTEXT.md`
- `product/02-mvp-scope-and-milestones.md`
- `specs/01-host-management.md`
- `specs/02-ssh-authentication-and-known-hosts.md`
- `engineering/02-ssh-sftp-library-spike.md`
- `specs/03-host-snapshots-and-status-probes.md`
- `engineering/01-local-data-and-encryption.md`
- `engineering/04-probe-command-contracts.md`
- `security/00-threat-model.md`
- `security/01-credential-storage-policy.md`
- `security/05-audit-retention-and-redaction.md`
- `product/03-success-metrics-and-privacy-measurement.md` if beta metrics are instrumented during MVP-0

Demoable outcome:

- User can add two Hosts, store Credential References safely, verify host keys, connect over SSH, collect read-only status, see connection/audit state, reopen offline, and inspect Last-Known View.
- MVP-0 Audit Record types are implemented for connection attempt, authentication failure, Known Host Verification accept/reject/change, probe start/success/failure, Last-Known View access, and Credential Reference lifecycle.

### Milestone 1: Host Overview and Status

Goal: harden the Host overview after MVP-0.

Required docs before build:

- `specs/03-host-snapshots-and-status-probes.md`
- `engineering/04-probe-command-contracts.md`
- `engineering/06-background-refresh-and-concurrency.md`
- `engineering/07-error-taxonomy.md`
- `design/01-navigation-and-layout.md`
- `design/03-component-states.md`

Demoable outcome:

- User can manage up to 20 Hosts and identify abnormal Hosts from the Host list in under 10 seconds using current or Last-Known View data.

### Milestone 2: Docker Actions

Goal: support common low-risk Docker workflows through SSH.

Required docs before build:

- `specs/04-docker-management.md`
- `engineering/05-docker-command-contracts.md`
- `security/03-docker-permission-policy.md`
- `security/02-command-risk-policy.md`
- `qa/01-acceptance-matrix.md`

Demoable outcome:

- User can list containers, view logs/inspect, and run start/stop/restart/pause/unpause with command preview, result blocks, permission errors, and Audit Records.

### Milestone 3: SFTP Files and Transfer Queue

Goal: make file transfer a first-class Host workflow.

Required docs before build:

- `specs/05-sftp-files-and-transfer-queue.md`
- `engineering/02-ssh-sftp-library-spike.md`
- `security/04-file-transfer-safety-policy.md`
- `design/02-screen-specs.md`
- `design/04-empty-error-and-confirmation-copy.md`

Demoable outcome:

- User can browse local and remote paths, upload/download, resolve conflicts, cancel/retry transfers, and complete the basic Transfer Job reliability test. Byte-accurate resume after reconnect requires a passed SSH/SFTP library spike before it becomes release-blocking.

### Milestone 4: Command Snippets and Command Blocks

Goal: replace repetitive terminal commands with auditable, structured actions.

Required docs before build:

- `specs/06-command-snippets-and-command-runs.md`
- `security/02-command-risk-policy.md`
- `specs/08-audit-log.md`
- `security/05-audit-retention-and-redaction.md`

Demoable outcome:

- User can create a Command Snippet, fill variables, execute it on one Host, cancel it, rerun it, and review structured output plus Audit Records.

### Milestone 5: Terminal and Workflow Polish

Goal: provide terminal escape hatch without reimplementing a full iTerm2 competitor.

Required docs before build:

- `specs/07-terminal-workflow.md`
- `engineering/03-terminal-component-spike.md`
- `design/05-accessibility-and-keyboard.md`
- `specs/09-settings-and-preferences.md`

Demoable outcome:

- User can choose external terminal handoff from Host detail. Embedded terminal tabs/splits/copy/paste move into this milestone only after the terminal component spike passes.

### Milestone 6: Release Hardening

Goal: prove MVP safety, reliability, and privacy.

Required docs before release:

- `product/03-success-metrics-and-privacy-measurement.md`
- `product/05-release-criteria.md`
- `engineering/08-observability-and-local-logs.md`
- `engineering/09-distribution-capability-matrix.md`
- `security/06-privacy-and-sync-policy.md`
- `qa/00-test-strategy.md`
- `qa/04-performance-and-reliability.md`
- `qa/05-release-evidence.md`

Demoable outcome:

- Release candidate passes the acceptance matrix, handles offline and error cases, protects credentials, and documents direct distribution versus App Store capability differences.

## 7. Remote Action Spec Template

Every Remote Action spec must include:

- User intent and entry points.
- Target Host, Environment restrictions, and permission assumptions.
- Exact command or SFTP operation preview shown before execution.
- Confirmation trigger and confirmation copy.
- Timeout, cancellation behavior, retry behavior, and non-rollbackable effects.
- Success state and failure state visible to the user.
- Audit Record fields.
- Redaction rules for command text, stdout, stderr, paths, usernames, hostnames, and errors.
- Local log behavior and debug export behavior.
- Acceptance tests and fixtures.

## 8. Remote Probe Spec Template

Status probes are Remote Probes, not Remote Actions. They do not use `security/02-command-risk-policy.md`, but they still require:

- Allowlisted commands only.
- Forbidden command categories such as writes, package installation, service control, Docker mutation, shell expansion of user-controlled input, and commands that enumerate secrets.
- Captured-field list per metric.
- Raw-output retention rule; default is parse-and-discard unless a user explicitly captures diagnostics.
- Redaction rules for process names, usernames, hostnames, paths, kernel/package versions where displayed or exported.
- Timeout, cancellation, parser fixture, unknown-state behavior, and audit fields.

## 9. Privacy-Preserving Measurement Baseline

The success metrics in the PRD are useful only if measured without violating the local-first promise.

Allowed before explicit sync:

- Local-only counters for activation, feature use, and retention.
- Optional opt-in aggregate telemetry that excludes server addresses, usernames, credentials, command output, stdout/stderr, local paths, remote paths, and raw error payloads.
- User-visible export/delete controls for any measurement data.

Required before beta telemetry:

- Event catalog with event names and excluded fields.
- Identity strategy that does not leak Host identity or user server inventory.
- Retention period and deletion behavior.
- Clear opt-in copy and Settings controls.
- QA checks proving sensitive fields are not emitted.

## 10. Critical State Machines To Specify

### 6.1 Host Connection

```mermaid
stateDiagram-v2
  [*] --> Idle
  Idle --> ResolvingDNS: connect
  ResolvingDNS --> OpeningTCP
  OpeningTCP --> SSHHandshake
  SSHHandshake --> KnownHostVerification
  KnownHostVerification --> Authenticating
  Authenticating --> Connected
  Connected --> Failed: connection lost
  ResolvingDNS --> Failed
  OpeningTCP --> Failed
  SSHHandshake --> Failed
  KnownHostVerification --> Failed: rejected
  Authenticating --> Failed
  Failed --> Idle: retry / edit host
  Connected --> Idle: disconnect
```

### 6.2 Transfer Job

```mermaid
stateDiagram-v2
  [*] --> Queued
  Queued --> CheckingConflict
  CheckingConflict --> AwaitingConflictResolution: collision
  AwaitingConflictResolution --> Queued: user chooses action
  CheckingConflict --> Transferring
  Transferring --> Paused
  Paused --> Transferring
  Transferring --> Completed
  Transferring --> Failed
  Failed --> Queued: retry
  Queued --> Cancelled
  Transferring --> Cancelled
  Paused --> Cancelled
```

### 6.3 Command Run

```mermaid
stateDiagram-v2
  [*] --> Draft
  Draft --> AwaitingVariables
  AwaitingVariables --> AwaitingConfirmation
  AwaitingConfirmation --> Running
  Running --> Succeeded
  Running --> Failed
  Running --> Cancelled
  Succeeded --> Audited
  Failed --> Audited
  Cancelled --> Audited
```

### 6.4 Docker Action

```mermaid
stateDiagram-v2
  [*] --> Selected
  Selected --> PreviewingCommand
  PreviewingCommand --> AwaitingConfirmation
  AwaitingConfirmation --> Running
  Running --> RefreshingDockerState
  RefreshingDockerState --> Completed
  Running --> Failed
  Failed --> Audited
  Completed --> Audited
```

## 11. Cross-Cutting Development Gates

Before MVP-0 implementation:

- Every MVP-0 feature has a spec with acceptance criteria.
- Docker Actions, SFTP Transfer Jobs, Command Snippets, and embedded Terminal depth are blocked until their feature gates are satisfied.
- Every MVP-0 Remote Probe defines allowlisted commands, forbidden command categories, captured fields, redaction, raw-output retention, timeout, failure display, and Audit Record fields.
- Every secret-bearing path has a storage and redaction rule.
- Every background operation has concurrency, timeout, retry, and cancellation behavior.
- Every user-visible error has a category and actionable message.
- `engineering/02-ssh-sftp-library-spike.md` proves MVP-0 auth modes, Known Host Verification support, keepalive, timeout, and cancellation behavior before SSH connection implementation.
- `security/00-threat-model.md`, `security/01-credential-storage-policy.md`, `security/05-audit-retention-and-redaction.md`, `specs/03-host-snapshots-and-status-probes.md`, and `engineering/04-probe-command-contracts.md` have concrete acceptance criteria before any MVP-0 Remote Probe implementation.

Before post-MVP-0 feature implementation:

- Every non-probe Remote Action defines preview, confirmation, cancellation, failure display, non-rollbackable effects, redaction, and Audit Record fields.
- `security/02-command-risk-policy.md` has concrete acceptance criteria before Docker Actions or Command Snippets.
- `security/04-file-transfer-safety-policy.md` has concrete acceptance criteria before SFTP write operations.

Before MVP-0 release:

- The app can open offline and show Last-Known View for configured Hosts.
- Known Host Verification rejects changed keys unless the user explicitly accepts the new trust decision.
- MVP-0 release evidence links each Safe Host Visibility requirement to passing tests or accepted known issues.
- Privacy measurement is explicit, opt-in where needed, and does not upload server addresses, usernames, credentials, command output, remote paths, local paths, raw probe output, or raw error payloads without explicit consent.

Before post-MVP-0 feature release:

- The app can open offline and show Last-Known View for configured Hosts.
- The app can manage 20 Hosts without UI instability.
- A basic Transfer Job can be cancelled, retried, and audited. 1GB pause/resume/reconnect recovery is beta-blocking only after the SFTP spike proves the selected library can support it safely.
- Docker logs/inspect/restart produce command previews and Audit Records.

Before full PRD P0 release:

- Direct distribution and App Store capabilities are documented separately.
- Release evidence links every full PRD P0 standard to passing test results or accepted known issues.

## 12. Immediate Documentation Backlog

MVP-0 blocking documentation tasks:

1. Write `product/02-mvp-scope-and-milestones.md` from the milestone sequence above.
2. Write `specs/02-ssh-authentication-and-known-hosts.md` before any connection UI work.
3. Run `engineering/02-ssh-sftp-library-spike.md` before committing to MVP-0 SSH connection, Known Host Verification, auth modes, keepalive, timeout, or cancellation behavior.
4. Write `specs/03-host-snapshots-and-status-probes.md` for read-only status, probe privacy, probe failures, and Last-Known View.
5. Write `engineering/04-probe-command-contracts.md` with allowlisted commands, forbidden command categories, captured fields, redaction, raw-output retention, timeouts, and parser fixtures.
6. Write `specs/08-audit-log.md` for connection attempt, authentication failure, Known Host Verification accept/reject/change, Remote Probe start/success/failure, Last-Known View access, and Credential Reference lifecycle Audit Records.
7. Write `security/00-threat-model.md`, `security/01-credential-storage-policy.md`, and `security/05-audit-retention-and-redaction.md` before storing Host metadata or Credential References.
8. Write `product/03-success-metrics-and-privacy-measurement.md` before any telemetry leaves the device.
9. Write `qa/01-acceptance-matrix.md` so every MVP-0 requirement maps to a testable release gate.

Post-MVP-0 feature-gate documentation tasks:

1. Extend `engineering/02-ssh-sftp-library-spike.md` before committing to SFTP pause/resume behavior.
2. Run `engineering/03-terminal-component-spike.md` before committing to embedded terminal tabs, splits, paste behavior, or keepalive.
3. Write `security/02-command-risk-policy.md` before Docker Actions or Command Snippets.
4. Write `engineering/05-docker-command-contracts.md` before any Docker Action implementation.
5. Write `security/04-file-transfer-safety-policy.md` before any SFTP write operation.

Distribution documentation tasks:

1. Write the direct distribution versus App Store capability matrix.
2. Explicitly state that direct-download is the scoped MVP target.
3. Keep Mac App Store behavior non-blocking until sandboxed file access, ssh-agent, SSH config import, known_hosts, and local shell behavior are proven.
4. Define complete screen specs for Add Host, Known Host Warning, Docker Permission Error, SFTP Conflict Resolution, Command Confirmation, and Audit Log.

## 13. Product Development Readiness Checklist

| Area | Current status | Required before build |
|---|---|---|
| Positioning | Ready | Keep aligned with PRD and competitor analysis. |
| Personas | Partial | Add concrete scenarios and top tasks per persona. |
| MVP scope | Partial | Split P0 into MVP-0 and post-MVP-0 gates with exclusions per milestone. |
| Visual direction | Ready for concept UI | Add screen specs and component states. |
| Data model | Conceptual | Add persistence schema, encryption boundary, retention, and migrations; treat `jumpHostId` as future nullable metadata excluded from MVP-0. |
| SSH auth | Incomplete | Define auth modes, passphrase, agent, known host verification, and failure states. |
| Remote Probes | Partial | Define allowlisted command contracts, forbidden commands, captured fields, redaction, raw-output retention, timeouts, parser fixtures, and audit events. |
| Docker | Partial | Define commands, timeouts, permissions, audit fields, and destructive exclusions. |
| SFTP | Partial | Define queue states, conflict handling, path safety, and separate basic retry from spike-gated resume semantics. |
| Command Snippets | Partial | Define variables, risk levels, environment restrictions, and output retention. |
| Terminal | Partial | Ship external handoff first unless the terminal spike proves embedded MVP depth early. |
| Security | Incomplete | Write threat model and policies before implementation. |
| QA | Incomplete | Write acceptance matrix and test host fixtures. |
| Distribution | Partial | Scope MVP to direct-download and document App Store as a future capability matrix. |

## 14. Final Recommendation

Proceed with Hostlight, but do not start full implementation from the current PRD alone. The correct next step is to create the MVP-0 blocking documents above, then build Safe Host Visibility first. That first engineering milestone should prove secure Host creation, SSH connection, Known Host Verification, read-only status, local storage, Last-Known View, and Audit Records before adding Docker Actions, SFTP, Command Snippets, or embedded Terminal depth.
