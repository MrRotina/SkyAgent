# Workspace endpoint protocol — offline contract

The logical grant ledger lives in ActionLab. It models a single-use
consent envelope bound to the endpoint session, command and nonce.
A prepared grant must be consumed before an attempt is recorded.
Independent delivery evidence, release confirmation and a later
matching observation are separate steps. A receipt alone is not
verification.

The ledger expects an independent observation source and monotonic
capture clock. It checks capability scope, observation generation,
focus, geometry, deadlines and attempt limits. A stopped or ambiguous
attempt cannot be replayed. Actual endpoint authentication, trusted
observation, native delivery, and input cleanup are not implemented by
the ledger.

The test-only WorkspacePort under Tests/Actions exercises the contract
on in-memory fixture state; it is not an application backend.
The ordinary workspace execution capability remains empty.

Run the synthetic regressions:

```sh
bash Scripts/run-actions.sh workspace-grant
bash Scripts/run-actions.sh workspace-port
bash Scripts/run-session.sh window-readonly
bash Scripts/run-session.sh home-short
```

These tests verify the logical and simulated paths, not real system
delivery.
