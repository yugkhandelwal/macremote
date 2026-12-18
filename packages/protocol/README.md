# MacRemote protocol

## Phase 2 input messages

Sent from the phone to the Mac as JSON text on the WebRTC data channel `input`. The Mac ignores them unless the owner chose **Allow Control** for that connection. Positions are fractions of the shared picture (0–1); `move` deltas are fractions of its width. `mods` is an optional list of `cmd`, `opt`, `ctrl` and `shift`. Buttons: `0` left, `2` right.

| Message | Effect |
| --- | --- |
| `{"t":"move","dx":0.01,"dy":-0.004}` | Move the pointer relative to where it is |
| `{"t":"moveTo","x":0.5,"y":0.25,"n":12}` | Move the pointer to a point on the display. `n` is optional and counts up; the Mac ignores a move whose `n` isn't above the last one, so late and repeated copies do nothing |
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
| Mac → phone | `mode {control, why?, pointer?, can?, name?}` | Whether the phone may control the Mac; sent on open and whenever it changes. `why: "accessibility"` means control waits for the Mac's Accessibility permission. `pointer: true` means the Mac can leave the pointer out of the picture (see below). `can` lists what `ask` may be used for: `view`, `watch`, `curtain`, `actions`, `icons`, `sound`, `extend`. `name` is the Mac's name. |
| Phone → Mac | `quality {v: "sharp", "full" or "fast"}` | `sharp` is up to about 3.3 million pixels, which the Mac encodes within a 60th of a second; `full` is every pixel, for a picture that is zoomed in or on a large screen; `fast` is a quarter of them. Macs from before `full` send every pixel for both. Allowed when viewing only. |
| Phone → Mac | `clip-get {id, copy}` | Copy tap: ask for the Mac clipboard's text. With `copy`, the Mac first presses ⌘C and waits up to a second for the clipboard to change, so one tap copies the current selection. Control-mode phones only. |
| Mac → phone | `clip {id, s, truncated}` or `clip {id, error}` | The clipboard text, at most 32,000 characters. |
| Phone → Mac | `clip-set {s, paste}` | Paste tap: set the Mac clipboard to `s` (at most 32,000 characters); with `paste`, also press ⌘V. Control-mode phones only. |
| Phone → Mac | `sources` | Screen button (Phase 6), control-mode phones only: list what the Mac can show. Reply `sources {current, list: [{id, kind, name, detail}]}`, where `kind` is `display` or `window` and `id` looks like `d:1` or `w:4242`; or `sources {error}`. Windows are listed if they're on screen, at least 200 × 150 points, and not MacRemote's own. |
| Phone → Mac | `source {id}` | Show that display or window. Reply `source {id, name}`, or `source {error}`. Choosing a window also brings it to the front, and pointer input then maps onto that window. |
| Mac → phone | `source {name, reason: "closed"}` | The window being shown closed; the Mac went back to the main display. |
| Phone → Mac | `media {k}` | Press one of the Mac's special keys: `volume-up`, `volume-down`, `mute`, `brightness-up`, `brightness-down`, `play`, `next`, `previous`. Control-mode phones only. |
| Mac → phone | `cursor {x, y, n}` | Where the pointer is within the picture (0–1), at most 30 times a second while it moves, so a zoomed-in picture can follow. `n` is the last numbered `moveTo` applied. Control-mode phones only. |
| Phone → Mac | `pointer {v: true}` | The phone draws the pointer itself: leave it out of the picture and send its image. Sent only after a `mode` with `pointer: true`. |
| Mac → phone | `cursor-image {png, w, h, x, y, of}` | The pointer's current shape: a base64 PNG, its size in points, its hot spot, and how many points wide the picture is. Sent when any of it changes. |

### Questions and answers

The phone sends `ask {id, q, …}` and the Mac replies once with `answer {id, …}`, or `answer {id, error}` with a sentence to show. Control-mode phones only. Messages may be up to 16 KB. With `quiet: true` a question doesn't count as using the Mac.

| `q` | Fields | Answer |
| --- | --- | --- |
| `view`, `view-do` | See `PhoneView.swift` | The front window's controls, or the result of using one |
| `watch` | `x, y, w, h` (0–1 of the picture), `goal` (`change` or `still`), `push? {endpoint, p256dh, auth, key}` | As `watch-state`. `key` is the private half of a VAPID key pair the phone made for this purpose; the Mac keeps it in memory only. |
| `watch-state`, `watch-stop` | | `{watching, goal?, since?}` |
| `curtain` | `on?` | `{on}`; without `on`, only reports |
| `extend` | `on?`, `w?`, `h?` (the picture's room on the phone) | `{on, w?, h?}`, the display's size in points. `on: true` adds a virtual display in that shape and shows it, `false` removes it. With only a size, the display takes the new shape if there is one; with neither, this only reports. Choosing another `source` removes the display |
| `actions` | | `{apps: [{id, n, run?}], shortcuts: [{id, n}]}` |
| `icon` | `item`, an app's `id` from the latest `actions`, or a window's `p` from `spaces` | `{png}`, base64, 96 pixels square |
| `open`, `shortcut` | `item`, an `id` from the latest `actions` | `{name, finished?}` |
| `lock` | | `{}` once the Mac is locked |
| `sound` | `on` | `{}`. Starts or stops the sound track; see below |
| `spaces` | | `{list: [{id, n, full, on, w}], ratio}`: the shown display's desktops and full-screen apps (`full`) in order; `on` is the one showing. `w` lists up to 12 windows, front first: `{id, n, a, p?, r}` with the title, the app, its path for `icon`, and `r`, `[x, y, width, height]` as parts of the display |
| `space` | `item`, an `id` from `spaces`; or `w`, a window's `id`; or `step`, −1 or 1 | `{}` once macOS has switched; for `step`, `{n, at, of}`: where that leaves the Mac. If a single window was showing, the picture goes back to the display first |

When a watch ends, the Mac sends `watched {title, body}` to its phone if it's connected, and a Web Push message (RFC 8291) if `push` was given. It sends only to the push services of Apple, Google and Mozilla.

### Sound

A page that can take it says `sound: "track"` in its `hello`. The offer then has a send-only audio track (Opus, 48 kHz stereo), in a stream of its own so the picture never waits for it. It carries nothing until the phone asks `sound {on: true}`. The phone's answer asks for stereo, 96 kbit/s and, where the browser has it, a copy of each packet inside the next (RED), so a lost packet is rarely heard.

### Sound channel (before 0.9.1)

Pages and Macs from before the track use this instead.

While Mac Sound is on, the phone opens a data channel named `sound`, unordered and without retransmission. Each message from the Mac is a packet number (4 bytes, big-endian) and 5 ms of 48 kHz sound: 240 frames of 16-bit little-endian samples, stereo, or mono while the picture is Fast. Silent packets aren't sent, but they are counted.

### Pointer channel

Once the Mac offers `pointer`, the phone opens a data channel named `pointer`, unordered and without retransmission, and sends numbered `moveTo` messages on it, so a lost packet never holds up the next move. The Mac accepts nothing else there. The last position goes again on `input` after a short pause and before any click, so it always arrives. The Mac never opens channels other than `input` and `files`: phone pages before 0.9 take any other channel for the input one.

## Files channel (Phase 5)

The Mac opens a second data channel, `files`, only for phones allowed to control it. Requests carry an `id` that the reply repeats. `folder` is an id from `folders`, and `path` is a list of names, one per level, never a path string.

| From | Message | Meaning |
| --- | --- | --- |
| Phone → Mac | `folders {id}` | List shared folders. Reply `folders {id, can?, folders: [{id, name, whole}]}`; `can` lists `resume` and `thumb` if the Mac knows them; `whole` is true for the whole Mac, which the phone shows with a warning. |
| Phone → Mac | `list {id, folder, path}` | List a folder. Reply `list {id, entries: [{n, d, s, m}], more?, total?}`: name, is a folder, size in bytes, modified time in seconds. Long folders arrive as several replies, all but the last with `more: true`. `total` is sent when the folder holds more items than the Mac lists. |
| Phone → Mac | `get {id, folder, path, from?, size?, m?}` | Download. Reply `file {id, name, size, m?, from?}`, then binary chunks, then `done {id, size, sha256}`. To continue a cut-off download, send how many bytes arrived in `from`, with the `size` and `m` (modified, in ms) from the first reply. The Mac starts at the `from` it answers: 0 if the file has changed. `sha256` always covers the whole file. |
| Phone → Mac | `thumb {id, folder, path}` | A small preview. Reply `thumb {id, jpg}` in base64, or `error`. |
| Phone → Mac | `put {id, folder, path, name, size, replace, token?}` | Upload into the folder at `path`. Reply `ready {id}`, or `exists {id}` if the name is taken and `replace` is false. The phone then sends binary chunks and `end {id, sha256?}`; the Mac replies `saved {id, name}`. An upload with a `token` (16 to 64 characters) is kept for 10 minutes after a lost connection: the same `put` again gets `ready {id, have}`, and the phone sends the rest. |
| Phone → Mac | `cancel {id, token?}` | Stop a transfer. The Mac deletes an unfinished upload. |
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
| Mac → phone | `offer {sdp, nonce, sig, ice?, iceText?, iceSig?}`, `denied`, `busy`, `hello-refused` | `sig` covers `macremote-offer\n<macId>\n<phoneNonce>\n<macNonce>\n<sdp>`. With TURN servers, `iceText` is them as one line of JSON and `iceSig` covers `macremote-offer-ice\n<macId>\n<phoneNonce>\n<macNonce>\n<iceText>\n<sdp>`. The phone uses TURN only from `iceText` with a valid `iceSig`; `ice` is the same list, unsigned, for phone pages before 0.9.4. The Mac starts capturing only once the answer's signature checks out. |
| Phone → Mac | `answer {sdp, sig}` | `sig` covers `macremote-answer\n<macId>\n<macNonce>\n<phoneNonce>\n<sdp>` |
| Either | `bye`, `ended {reason?, minutes?}`, `stats` | Hang up, or report playback numbers. The phone stays disconnected after `stopped`, `off`, `idle` (with the limit in `minutes`), `removed`, `replaced` or no reason (Macs before 0.9), and reconnects by itself after anything else: `lost`, `access` (its rights changed) or `no-display` |

Keys are P-256 (raw uncompressed, base64url); signatures are ECDSA SHA-256 in 64-byte r‖s form. A device ID is the first 22 base64url characters of the SHA-256 of its public key.
