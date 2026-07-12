# Local Runtime Technical Design

- The existing AppModel Local Runtime owner continues to provide typed
  discovery, resources, details, plans, progress, outcomes, history, and
  diagnostics projections.
- One reusable resource workspace composes domain-specific typed rows and
  inspectors; it does not erase domain differences or introduce a universal
  process runner.
- Dashboard counts and resource pages derive from the same current/Last-Known
  snapshots. Availability and partial failures remain per-domain.
- Registry secret stays view-local and crosses once through the existing typed
  one-shot boundary. History and diagnostics consume redacted typed models.
- System/update and resource mutation reviews retain exact plan, confirmation,
  drift, and five-outcome contracts.

No real runtime mutation is used outside approved controlled fixtures.
