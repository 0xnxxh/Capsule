# Hostlight Context

Hostlight is a macOS-native server workspace for developers and lightweight operators who use SSH as the trust boundary for remote status, Docker, file transfer, command execution, and terminal workflows.

## Language

**Host**:
A remote machine saved as a managed server asset in Hostlight. A Host has connection identity, grouping metadata, health state, file paths, command history, and audit history.
_Avoid_: Server row, session string, machine entry

**Workspace**:
A top-level local organization space for Hosts, groups, smart views, snippets, and audit records.
_Avoid_: Organization, project. Use "team" only for personas or business context until a future Team/Vault product model is specified.

**Group**:
A user-defined collection of Hosts inside a Workspace.
_Avoid_: Folder when describing product concepts

**Tag**:
A lightweight label used to filter, search, and visually classify Hosts.
_Avoid_: Group when the Host can have multiple labels

**Environment**:
A Host classification that indicates operational risk, such as production, staging, development, or homelab.
_Avoid_: Tag when risk policy depends on the value

**Host Snapshot**:
The latest locally stored observation of a Host's reachability, health metrics, Docker summary, and collection errors.
_Avoid_: Monitoring event, telemetry record

**Health Indicator**:
A compact user-facing summary of a Host's current or last-known condition, including clear reasons when abnormal.
_Avoid_: Red dot without reason, monitoring alert

**Remote Action**:
Any operation Hostlight initiates over SSH or SFTP that can change remote state or retrieve user-selected remote data.
_Avoid_: Background job when user intent and auditability matter

**Remote Probe**:
A read-only command Hostlight runs over SSH to collect a Host Snapshot. A Remote Probe must be allowlisted, bounded, parsed, redacted where needed, and audited separately from user-triggered Remote Actions.
_Avoid_: Silent background command, generic Remote Action

**Command Snippet**:
A reusable command template with variables, environment constraints, and a risk level.
_Avoid_: Macro, script, automation unless it performs multi-step logic

**Command Run**:
A single execution of a rendered Command Snippet or ad hoc command against one Host.
_Avoid_: Terminal session, log line

**Command Block**:
The structured UI record of a Command Run, including the rendered command, timing, exit code, stdout, stderr, and follow-up actions.
_Avoid_: Raw terminal output

**Audit Record**:
A local, user-reviewable record of a connection, trust decision, Remote Probe lifecycle, Last-Known View access, Credential Reference lifecycle, Remote Action, Docker Action, Transfer Job, or Command Run.
_Avoid_: Analytics event, cloud log

**Credential Reference**:
A local reference from Hostlight metadata to secret material stored in macOS Keychain or an approved system credential source.
_Avoid_: Password field, secret copy

**Known Host Verification**:
The user-visible trust decision for an SSH host key fingerprint, including first-use confirmation and changed-key warning.
_Avoid_: Silent SSH acceptance

**Docker Action**:
A Remote Action targeting Docker state through the Host's SSH trust channel.
_Avoid_: Docker API call when the product contract is SSH-first

**Destructive Docker Action**:
A Docker Action that can delete containers, images, volumes, networks, or build cache.
_Avoid_: Cleanup, prune shortcut

**Transfer Job**:
A single queued SFTP upload or download with progress, conflict handling, cancellation, and retry state.
_Avoid_: File copy when queue behavior matters

**Conflict Resolution**:
The user's explicit decision for handling a Transfer Job path collision.
_Avoid_: Silent overwrite

**Last-Known View**:
The offline Host detail view based on the most recent Host Snapshot and audit records.
_Avoid_: Empty state for a previously configured Host
