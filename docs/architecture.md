# Phase 0 architecture

One Git repository contains three future runtime pieces:

```text
Phone browser PWA  <-- WebRTC media/data -->  macOS agent
       |           WSS signaling              |
       +------------ server ------------------+
                        |
                   STUN / TURN
```

The long-term Mac agent uses ScreenCaptureKit to obtain frames, VideoToolbox for H.264, and a native WebRTC peer. The browser receives video and later sends input over data channels. Signaling exchanges connection setup only. STUN discovers direct paths; TURN is a conditional fallback. The remote connection must be authenticated and its WebRTC identity bound to paired device keys before internet deployment.

**Implemented in Phase 0:** local AppKit status app with screen-capture and Accessibility permission probes; static browser scaffold; localhost-only WebSocket hello service. The service sends no SDP and cannot control the Mac.

**Next architecture decision:** choose a maintained native WebRTC binding after a real phone playback experiment. See `docs/phase-0-status.md` for current gate state.
