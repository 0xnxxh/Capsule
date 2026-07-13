# Gate 8 Parent Execution Plan

1. Complete and archive Design Foundation.
2. Complete and archive Responsive Shell.
3. Complete and archive Hosts and Security.
4. Complete and archive Commands and Terminal.
5. Complete and archive Remote Docker and Compose.
6. Complete and archive Local Runtime.
7. Complete and archive Tools and Settings.
8. Complete Integration and Release QA.
9. Perform a requirement-by-requirement parent audit, update all authoritative
   docs, commit the integration evidence, and archive the parent.

For each child: run `trellis-before-dev`, implement with behavior tests first,
run `trellis-check` or equivalent, perform isolated Computer Use and same-state
design QA, update specs/docs, run `graphify update .`, review diff/secrets,
commit, and archive. Do not push.
