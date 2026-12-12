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

## Data channel messages besides input

Sent over the same `input` data channel as the Phase 2 input messages.

| From | Message | Meaning |
| --- | --- | --- |
| Mac → phone | `mode {control, why?}` | Whether the phone may control the Mac; sent on open and whenever it changes. `why: "accessibility"` means control waits for the Mac's Accessibility permission. |
| Phone → Mac | `quality {v: "sharp" or "fast"}` | Full Retina pixels, or a quarter as many for less delay. Allowed when viewing only. |
| Phone → Mac | `clip-get {id, copy}` | Copy tap: ask for the Mac clipboard's text. With `copy`, the Mac first presses ⌘C and waits up to a second for the clipboard to change, so one tap copies the current selection. Control-mode phones only. |
| Mac → phone | `clip {id, s, truncated}` or `clip {id, error}` | The clipboard text, at most 32,000 characters. |
| Phone → Mac | `clip-set {s, paste}` | Paste tap: set the Mac clipboard to `s` (at most 32,000 characters); with `paste`, also press ⌘V. Control-mode phones only. |
| Phone → Mac | `sources` | Screen button (Phase 6), control-mode phones only: list what the Mac can show. Reply `sources {current, list: [{id, kind, name, detail}]}`, where `kind` is `display` or `window` and `id` looks like `d:1` or `w:4242`; or `sources {error}`. Windows are listed if they're on screen, at least 200 × 150 points, and not MacRemote's own. |
| Phone → Mac | `source {id}` | Show that display or window. Reply `source {id, name}`, or `source {error}`. Choosing a window also brings it to the front, and pointer input then maps onto that window. |
| Mac → phone | `source {name, reason: "closed"}` | The window being shown closed; the Mac went back to the main display. |
| Phone → Mac | `media {k}` | Press one of the Mac's special keys: `volume-up`, `volume-down`, `mute`, `brightness-up`, `brightness-down`, `play`, `next`, `previous`. Control-mode phones only. |
| Mac → phone | `cursor {x, y}` | Where the pointer is within the picture (0–1), at most 30 times a second while the phone moves it, so a zoomed-in picture can follow. Control-mode phones only. |

## Files channel (Phase 5)

The Mac opens a second data channel, `files`, only for phones allowed to control it. Requests carry an `id` that the reply repeats. `folder` is an id from `folders`, and `path` is a list of names, one per level, never a path string.

| From | Message | Meaning |
| --- | --- | --- |
| Phone → Mac | `folders {id}` | List shared folders. Reply `folders {id, folders: [{id, name, whole}]}`; `whole` is true for the whole Mac, which the phone shows with a warning. |
| Phone → Mac | `list {id, folder, path}` | List a folder. Reply `list {id, entries: [{n, d, s, m}]}`: name, is a folder, size in bytes, modified time in seconds. |
| Phone → Mac | `get {id, folder, path}` | Download. Reply `file {id, name, size}`, then binary chunks, then `done {id, size, sha256}`. |
| Phone → Mac | `put {id, folder, path, name, size, replace}` | Upload into the folder at `path`. Reply `ready {id}`, or `exists {id}` if the name is taken and `replace` is false. The phone then sends binary chunks and `end {id, sha256?}`; the Mac replies `saved {id, name}`. |
| Phone → Mac | `cancel {id}` | Stop a transfer. The Mac deletes an unfinished upload. |
| Mac → phone | `error {id, error}` | The request was refused or failed; `error` is a sentence to show. |

Binary chunks start with the transfer id as 4 bytes, big-endian, followed by at most 64 KB of the file. Uploads are limited to 4 GB, and at most 4 transfers run at once.

## Phase 3 relay messages

Sent as JSON text over WebSockets to the relay: the Mac at `/ws/mac/<macId>`, phones at `/ws/phone/<macId>`. The relay wraps phone messages as `{"t":"from","cid":…,"m":…}` for the Mac and delivers the Mac's `{"t":"to","cid":…,"m":…}` to that phone. Messages are limited to 64 KB and a per-minute rate.

| From | Message | Meaning |
| --- | --- | --- |
| Relay → Mac | `challenge {nonce}` | Mac answers `auth {pub, sig}` signing `macremote-room\n<macId>\n<nonce>` within 10 seconds, or the relay closes it. The relay replies `ready {ice}`. |
| Mac ↔ relay | `ice` → `ice {ice}` | Fresh TURN servers (`[{urls, username, credential}]`), empty unless the relay's owner set up Cloudflare TURN. The Mac asks every six hours. |
| Relay → phone | `mac-online`, `mac-offline` | Whether the Mac is connected |
| Phone → Mac | `pair-request {pub, name, proof}` | `proof` is HMAC-SHA256 with the QR secret over `macremote-pair\n<macId>\n<pub>`. Both sides show a six-digit code: the first 4 bytes, big-endian, mod 1,000,000, of HMAC-SHA256 with the QR secret over `macremote-code\n<macId>\n<pub>`. |
| Mac → phone | `pair-ok {macPub, sig}` or `pair-denied {reason}` | `sig` covers `macremote-paired\n<macId>\n<pub>` |
| Phone → Mac | `hello {pub, nonce, time, sig}` | Ask for a session. `sig` covers `macremote-hello\n<macId>\n<pub>\n<nonce>\n<time>` (`time` in milliseconds). The Mac ignores a hello that's unsigned, more than 2 minutes off, or reuses a nonce, and answers `hello-refused`. |
| Mac → phone | `offer {sdp, nonce, sig, ice?}`, `denied`, `busy`, `hello-refused` | `sig` covers `macremote-offer\n<macId>\n<phoneNonce>\n<macNonce>\n<sdp>`. `ice` passes on the relay's TURN servers. The Mac starts capturing only once the answer's signature checks out. |
| Phone → Mac | `answer {sdp, sig}` | `sig` covers `macremote-answer\n<macId>\n<macNonce>\n<phoneNonce>\n<sdp>` |
| Either | `bye`, `ended {reason?}`, `stats` | Hang up (`reason: "idle"` when the Mac ends a session after 30 minutes without use), or report playback numbers |

Keys are P-256 (raw uncompressed, base64url); signatures are ECDSA SHA-256 in 64-byte r‖s form. A device ID is the first 22 base64url characters of the SHA-256 of its public key.
