# MacRemote protocol

## Phase 2 input messages

Sent from the phone to the Mac as JSON text on the WebRTC data channel `input`. The Mac ignores them unless the owner chose **Allow Control** for that connection. Positions are fractions of the shared picture (0–1); `move` deltas are fractions of its width. `mods` is an optional list of `cmd`, `opt`, `ctrl` and `shift`. Buttons: `0` left, `2` right.

| Message | Effect |
| --- | --- |
| `{"t":"move","dx":0.01,"dy":-0.004}` | Move the pointer relative to where it is |
| `{"t":"moveTo","x":0.5,"y":0.25}` | Move the pointer to a point on the display |
| `{"t":"down","b":0}`, `{"t":"up","b":0}` | Press or release a button |
| `{"t":"click","b":2,"mods":["cmd"]}` | Click; repeats within 0.45 s count as double or triple clicks |
| `{"t":"scroll","dx":0,"dy":-30}` | Scroll by pixels |
| `{"t":"key","k":"c","mods":["cmd"]}` | Press and release a key: a letter, digit, symbol, `Enter`, `Tab`, `Escape`, `Backspace`, `Delete`, an arrow, `Home`, `End`, `PageUp`, `PageDown`, `Space` or `F1`–`F12` |
| `{"t":"text","s":"héllo"}` | Type up to 256 characters |

The Mac sends `{"t":"mode","control":true}` or `false` when the channel opens. Messages over 2 KB or beyond 400 per second are dropped.

## Phase 3 relay messages

Sent as JSON text over WebSockets to the relay: the Mac at `/ws/mac/<macId>`, phones at `/ws/phone/<macId>`. The relay wraps phone messages as `{"t":"from","cid":…,"m":…}` for the Mac and delivers the Mac's `{"t":"to","cid":…,"m":…}` to that phone. Messages are limited to 64 KB and a per-minute rate.

| From | Message | Meaning |
| --- | --- | --- |
| Relay → Mac | `challenge {nonce}` | Mac answers `auth {pub, sig}` signing `macremote-room\n<macId>\n<nonce>` |
| Relay → phone | `mac-online`, `mac-offline` | Whether the Mac is connected |
| Phone → Mac | `pair-request {pub, name, proof}` | `proof` is HMAC-SHA256 with the QR secret over `macremote-pair\n<macId>\n<pub>` |
| Mac → phone | `pair-ok {macPub, sig}` or `pair-denied {reason}` | `sig` covers `macremote-paired\n<macId>\n<pub>` |
| Phone → Mac | `hello {pub, nonce}` | Ask for a session |
| Mac → phone | `offer {sdp, nonce, sig}`, `denied`, `busy` | `sig` covers `macremote-offer\n<macId>\n<phoneNonce>\n<macNonce>\n<sdp>` |
| Phone → Mac | `answer {sdp, sig}` | `sig` covers `macremote-answer\n<macId>\n<macNonce>\n<phoneNonce>\n<sdp>` |
| Either | `bye`, `ended`, `stats` | Hang up, or report playback numbers |

Keys are P-256 (raw uncompressed, base64url); signatures are ECDSA SHA-256 in 64-byte r‖s form. A device ID is the first 22 base64url characters of the SHA-256 of its public key.
