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

From Phase 3 the phone page and relay are served over HTTPS from Cloudflare, replacing the Phase 1 Wi-Fi server. Devices pair with signed keys (ADR 0003): the relay cannot join a session, read the video, or approve a phone, but it can block or delay connections and sees connection metadata such as IP addresses. A lost phone is removed with **Remove** on the Mac. Anyone holding an unlocked paired phone can connect while remote access is on.

From Phase 2 an approved phone can click and type as the owner. Control needs a separate **Allow Control** choice and the macOS Accessibility grant. Input exists only for the live connection and is released when it ends, and messages are size- and rate-limited. Anyone who gets control can do anything the signed-in user can, so approve only your own phone.

Clipboard text moves only when the owner taps Copy or Paste on a phone allowed to control the Mac, at most 32,000 characters, over the encrypted data channel. The Mac never pushes its clipboard by itself. The relay forwards only connection setup. Screen, input, and future clipboard and file data never pass through it.
