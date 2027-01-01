# Workspace code identity — read-only verification

This component uses the macOS Security framework, not a process name,
advertised PID or model-provided identity. A production role's independently
configured pin requires a signing identifier, Team ID, code-directory hash and
exact designated requirement. Validation requires the Apple signing chain and
team requirement in addition to the configured identifier and code hash. The
actual identifier, team, designated requirement and code hash are compared
after strict static validity checking. Host and endpoint pins must identify
distinct signed executables.

Static file validation establishes the signature of the exact configured
file or bundle; it cannot identify a running peer. For a live XPC sender,
`SecCodeCreateWithXPCMessage` resolves the sender of the original received
message from its associated system audit token. The verifier checks dynamic
validity and the corresponding static code, then rechecks dynamic validity.
There is no PID fallback or trust in identity claims inside the message.
It returns a typed read-only measurement and local monotonic completion time,
not a native endpoint, action grant, or permission.

The dedicated test path (compiled only for the fixture) can verify an
ad-hoc signed synthetic executable and a separately supplied dedicated
fixture bundle. Ad-hoc fixture pins cannot be admitted into a production
role pair and the fixture factory is absent from ordinary builds. The
test creates an anonymous same-process XPC connection and verifies the
sender identity even when the message contains false identity claims.
An unconnected dictionary is rejected. This verifies the system API in
a synthetic context, not a separate production host/controller pair.

Run the self-contained fixture:

```sh
bash Scripts/run-actions.sh workspace-identity
```

An independently pinned dedicated fixture may be supplied as four additional
arguments: its exact path, identifier, code hash and designated requirement.
The runner does not launch that bundle or sign it.

A production endpoint still needs independently provisioned role signing
identities and keys, an authenticated transport and a binding from each
original XPC message observation into its connection/session and approved
command. Neither a static measurement nor a fixture measurement may establish
that binding. Actual delivery, local release watchdog and independent visual
effect verification remain separate. The ordinary workspace execution
capability remains empty.
