# Workspace mutual trust — offline round trip

The one-way hello verifier establishes the configured endpoint key proof
and a connection-bound independent peer measurement. A separate endpoint
session now verifies its own held hello against its configured policy and
issues a second one-use challenge bound to the exact signed hello.

The host must first verify the endpoint hello. That verified result is a
reference-scoped, nonrenewable token: it may authorize a single host proof
payload, and the resulting intent may issue only one payload and reserve
only one final verifier. The host proof uses a separate signature domain
and echoes the endpoint challenge nonce, connection, both session IDs,
and signed-hello digest. The endpoint verifies the host's independently
configured role key and artifact pin, a fresh independent host measurement,
and the complete transcript. Role pins must be distinct.

An endpoint that accepts the host proof provides a role-separated signed
finish receipt binding the exact two-packet transcript. Until the host
verifies this receipt with the original endpoint key and a fresh independent
peer measurement, the host has no confirmed round trip. The verifier consumes
even a failed attempt. New sessions mint fresh IDs and cannot adopt an old
endpoint session.

This protocol is offline verification. The fixture signs with ephemeral keys.
It does not establish actual OS executable identity or trusted key custody.
A future signed endpoint adapter must independently obtain and recheck peer
measurements over an authenticated connection and protect both role keys.
The negotiated command shapes are not a per-action grant; neither successful
mutual verification nor a signed receipt enables the ordinary workspace
route. No actual native delivery or endpoint process is implemented here.

Run the fixture:

```sh
bash Scripts/run-actions.sh workspace-mutual
bash Scripts/run-actions.sh workspace-handshake
```

The fixture checks both role proofs and the signed final receipt, transcript
and session binding, failed/repeated claims, reflection, pin substitution,
malformed messages, expiry, cancellation and mismatched peer measurements.
