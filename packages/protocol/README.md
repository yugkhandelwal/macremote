# Experimental protocol v0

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

## Phase 0 local hello

The Phase 0 service accepts only a localhost WebSocket `hello` message. It does **not** implement pairing, authentication, WebRTC offer/answer/ICE forwarding, or any remote-control command. Do not deploy it publicly.

Envelope fields:

```json
{"version":0,"type":"hello","requestId":"example-1","payload":{}}
```

Successful response:

```json
{"version":0,"type":"hello-ack","requestId":"example-1","payload":{"phase":0}}
```

Maximum client frame payload: 8192 bytes. Unsupported messages receive an `error` reply. Version 1 will define authenticated pairing, SDP offer/answer, ICE candidate, session termination, message expiry, and device identity binding before any internet deployment.
