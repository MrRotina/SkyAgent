# Dedicated two-process read-only transport test

`bash Scripts/run-actions.sh workspace-private-fixture` compiles two distinct
synthetic executables in a private temporary directory. The test runner pins
each artifact independently from its local ad-hoc signature before launch.
The host and endpoint establish a private, connected Unix domain socket;
there is no published Mach service, installed helper, permission change,
window, keyboard or mouse access.

Both processes use Darwin's `LOCAL_PEERTOKEN` to obtain the kernel's
connection peer audit token, then Security.framework to validate the live
code and strict pinned static identity. This fixture-only verifier is
compiled only under `WORKSPACE_CODE_FIXTURE`; it cannot satisfy production
role pins or replace the original-message XPC verifier. The test does not
transfer socket descriptors or claim a connection peer token attests arbitrary
forwarders, exec changes, or individual XPC messages.

After identity checks, distinct ephemeral keys and nonces bind a signed
two-way transcript on the dedicated channel. These keys are channel-bound
test keys, not independently provisioned production keys. Each fixed-length
command and signed receipt is verified against the session, sequence,
operation and exact command digest. The only command reads a constant
synthetic value. Two separate processes exchange two successful receipts;
wrong role pins on either side, replayed command, unknown operation and
corrupted receipt fail closed. The real application remains unconnected.

Production requires independently provisioned non-ad-hoc role identities,
key custody, a trusted private transport that can measure each original
received message and bind it to its session, and endpoint-specific consent
and action/release evidence. The fixture cannot establish those properties or
grant native input capability.
