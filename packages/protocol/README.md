# Experimental protocol v0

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
