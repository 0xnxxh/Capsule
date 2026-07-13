# Tools and Settings

## Goal

Complete the Precision Workbench migration for Command Snippets library/editor,
Global and Host Audit, and the full Settings information architecture.

## Dependency

Starts after the feature children that define the shared workflows and settings
contracts are complete.

## Requirements

- Migrate Command Snippets library/editor with typed variable, risk,
  environment, timeout, confirmation, validation, and secret-redaction behavior.
- Migrate Global/Host Audit filters, results, empty states, and clear review
  without exposing commands, output, terminal data, or secrets.
- Implement working General, Security, Local Data, and Terminal Settings section
  navigation using shared controls and localized copy.
- Integrate appearance/language foundation, Vault/Known Host policy, data path/
  backup/restore/Audit retention, and Terminal font/scrollback/theme/paste
  settings only where existing domain contracts support them; unsupported
  controls must not be simulated.
- Preserve persistence, backup, security, and error behavior.

## Acceptance Criteria

- [x] Snippets, Audit, and all supported Settings sections use shared components,
      localized copy, and responsive layouts.
- [x] Settings controls change real behavior or are omitted/explicitly marked
      unsupported; no mock success is introduced.
- [x] Audit and backup security/redaction contracts remain green.
- [x] Theme/locale/size/state screenshots, full checks, docs, commit, and archive
      are complete with no P0-P2.
