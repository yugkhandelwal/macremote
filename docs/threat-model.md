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
| Remote path escapes allowed folders | Done in Phase 5: owner-chosen folders only; the phone sends a folder id and single names, never a path; `..`, hidden names, separators and control characters are refused; links are followed and the result must stay inside the folder (`tools/test-mac.sh`). |
| Secrets leak through source/CI/logs | Root ignore rules, no secrets in repo, masked CI secrets, logs without sensitive payloads. |
| Public unauthenticated Phase 0 server | Bind to `127.0.0.1` only, refuse non-loopback host. Do not deploy it. |

From Phase 3 the phone page and relay are served over HTTPS from Cloudflare, replacing the Phase 1 Wi-Fi server. Devices pair with signed keys (ADR 0003): the relay cannot join a session, read the video, or approve a phone, but it can block or delay connections and sees connection metadata such as IP addresses. A lost phone is removed with **Remove** on the Mac. Anyone holding an unlocked paired phone can connect while remote access is on.

From Phase 2 an approved phone can click and type as the owner. Control needs a separate **Allow Control** choice and the macOS Accessibility grant. Input exists only for the live connection and is released when it ends, and messages are size- and rate-limited. Anyone who gets control can do anything the signed-in user can, so approve only your own phone.

Clipboard text moves only when the owner taps Copy or Paste on a phone allowed to control the Mac, at most 32,000 characters, over the encrypted data channel. The Mac never pushes its clipboard by itself. The relay forwards only connection setup. Screen, input, clipboard and file data never pass through it.

From Phase 5 a phone allowed to control the Mac can list, download and upload files, but only inside folders the owner shares from the Mac window (none by default). View-only phones get no file access. The owner can share the whole Mac instead, after a warning; while it's shared, the Mac window and the phone both show a warning, and hidden files stay hidden. Uploads go to a hidden temporary file beside the target, are checked for size and SHA-256 (files up to 128 MB), and replace an existing file only after the owner confirms on the phone. Downloads are held in the phone's memory, up to 1 GB, until saved. A path check happens before each file is opened, so a link swapped in between check and open could still be followed; this needs write access to the shared folder on the Mac itself.

The Mac's private key is in the login keychain from Phase 5. Sessions end after 30 minutes without input or file activity. An activity log on the Mac (**Activity Log** in the window) records pairing, removals, refusals, session start, end and route, and file transfers by name and size. It never records screen content, key presses, clipboard text, file contents, codes or keys, and keeps 90 days or 2,000 lines.

If a paired phone may be compromised, **Remove** it on the Mac. If the Mac's key may be compromised, delete the "MacRemote identity key" item in Keychain Access, then pair phones again.
