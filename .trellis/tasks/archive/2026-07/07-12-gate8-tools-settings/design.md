# Tools and Settings Technical Design

- Command Snippets remain persisted typed Core values; editor Views own only
  draft input and never persist secret variable values.
- Audit Views consume redacted AuditRecord projections and preserve the
  separation from Local Runtime History.
- Settings becomes a section-selected workspace. Each control binds to an
  existing real preference or operation; unsupported prototype concepts are not
  rendered as functional controls.
- Appearance/language use the Design Foundation preference store; metadata,
  backup/restore, Vault, and probe settings retain their existing owners.
- All owned copy uses the catalog and all forms use shared field/select/toggle/
  review/failure components.
