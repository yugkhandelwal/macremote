# Initial threat model

## Assets

Mac screen pixels, input control, clipboard contents, selected files, persistent device keys, session tokens, and connection metadata.

## Trust boundaries

Phone browser ↔ signaling service; phone ↔ WebRTC peer; Mac agent ↔ macOS capture/input/file APIs; public network ↔ private Mac. A signaling server may be malicious or compromised. A paired phone may be lost.

## Threats and required future controls

| Threat | Control before internet use |
| --- | --- |
| Unpaired device requests a session | One-time QR pairing challenge, explicit Mac approval, stored device public keys. |
| Signaling server substitutes peer/SDP | Authenticate messages and bind the WebRTC DTLS fingerprint to the paired peer identity. |
| Replay or brute-force pairing | Short token lifetime, single use, rate limits, nonces, rejection logs. |
| Lost phone retains access | Local revocation, session termination, key rotation procedure. |
| Remote path escapes allowed folders | Canonical path validation, symlink policy, selected roots only. |
| Secrets leak through source/CI/logs | Root ignore rules, no secrets in repo, masked CI secrets, logs without sensitive payloads. |
| Public unauthenticated Phase 0 server | Bind to `127.0.0.1` only, refuse non-loopback host. Do not deploy it. |

The Phase 1 Wi-Fi server (`lan-server.mjs`) listens on the local network over plain HTTP, guarded by a per-run link token and owner approval of each viewer. Someone able to intercept home Wi-Fi traffic could read the token or substitute a viewer, so it is for a trusted network only and must not be port-forwarded.

From Phase 2 an approved phone can click and type as the owner. Control needs a separate **Allow Control** choice and the macOS Accessibility grant. Input exists only for the live connection and is released when it ends, and messages are size- and rate-limited. Anyone who gets control can do anything the signed-in user can, so approve only your own phone.

Phase 0 WebSocket framing is a local experiment, not a hardened production transport. No screen, input, clipboard, or file messages are accepted by it.
