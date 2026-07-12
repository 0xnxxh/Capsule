# Remote Docker and Compose Technical Design

- AppModel remains the owner of Host-bound discovery, sampled snapshots, active
  request, mutation plan, confirmation, and outcome.
- Shared resource tables receive typed rows and selection bindings; inspectors
  receive typed details. Neither constructs Docker commands or reparses output.
- Responsive tables use column priority and scoped horizontal overflow; compact
  layouts move detail into an overlay inspector without changing selection.
- Typed failures and freshness map one-to-one into shared state/failure surfaces.
- Mutation review uses the exact Core impact/confirmation and invalidates on
  drift; result presentation separates execution from truth verification.

The SSH/Docker adapter boundary, no-TCP/no-sudo policy, and memory-only output
remain unchanged.
