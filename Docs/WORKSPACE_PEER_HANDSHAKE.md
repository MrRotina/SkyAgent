# Workspace peer handshake — offline verification

The handshake verifier checks a versioned, fixed-length, domain-separated
Ed25519 signed hello. A fresh challenge contains the connection epoch,
host session, nonce and requested command shapes. The hello echoes that
challenge, identifies an endpoint session, and supplies a declared artifact
digest and supported subset of command shapes. Unknown capability bits,
malformed messages and capability escalation are refused.

The verifier uses independently configured public key and artifact digest
pins. The declared digest in a signed hello is not proof of the executable
running on the peer. A trusted future connection adapter must separately
measure the live peer and bind that measurement to its connection and session.
The verification routine accepts only a fresh independent measurement using
the same local monotonic clock. A challenge is single-use, including failed
or cancelled attempts.

A successful result establishes proof of possession of the configured key
and consistency with the supplied independent measurement; the resulting
capability subset is not an authorization for any action. The ordinary
workspace route remains disabled. No native endpoint or authenticated
transport is provided. Actual code identity verification, key management,
independent mutual host authentication, and per-command consent and release
must remain separate.

Run the pure fixture:

```sh
bash Scripts/run-actions.sh workspace-handshake
```

The fixture generates ephemeral signing keys in memory. It verifies actual
signatures and rejects malformed, replayed, expired, mismatched, tampered or
excess-capability messages. It does not perform an OS-level code-signing
check.
