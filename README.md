# MacRemote

Personal Mac remote-control app, in Phase 2: the owner views the live Mac screen on an iPhone over home Wi-Fi and can control it once approved on the Mac. See `docs/phase-2-status.md`. This is one Git repository containing the macOS Xcode app, a phone web viewer scaffold, a local signaling scaffold, and protocol documentation. Remote control is **not available yet**.

## Layout

- `apps/mac-agent/MacRemote/MacRemote.xcodeproj`: macOS AppKit app and native capability checks.
- `apps/phone-web`: local phone viewer placeholder.
- `services/signaling`: localhost-only WebSocket signaling experiment.
- `packages/protocol`: version 0 experimental message contract.
- `docs`: project plans, architecture, threat model, test matrix, decisions, and spike results.

## Requirements

- macOS 15 or later, Xcode 16 or later for the ScreenCaptureKit API path used here.
- Node.js 26.3.0 for the local web and signaling scaffolds (see `.nvmrc`). No npm dependencies are required.
- The owner's iPhone 13 Pro Max and Safari/Chrome for the WebRTC playback gate; exact OS and browser versions remain to be recorded in `docs/test-matrix.md`.

## Mac app

Open `apps/mac-agent/MacRemote/MacRemote.xcodeproj` in Xcode and run the shared `MacRemote` scheme on My Mac. The app has buttons to check screen capture and Accessibility permissions. An explicit **Test Pointer Event** button sends a one-pixel local pointer movement and restores its position after Accessibility permission is granted. **Check H.264 Encoder** encodes one synthetic frame without saving it. **Start Screen Sharing** shows your live screen to one phone you approve; see `docs/phase-1-status.md`. **Test Pattern Demo** sends synthetic colors over local Wi-Fi when the temporary demo server is running; see `tools/webrtc-spike/README.md`. Permission grants are performed by macOS. Remote input runs only for a phone you choose **Allow Control** for.

Command-line build:

```sh
xcodebuild -project apps/mac-agent/MacRemote/MacRemote.xcodeproj \
  -scheme MacRemote -destination 'platform=macOS' \
  -derivedDataPath .build/xcode CODE_SIGNING_ALLOWED=NO build
```

## Local web and signaling

From separate terminals at the repository root:

```sh
node services/signaling/server.mjs
node apps/phone-web/server.mjs
```

Open `http://127.0.0.1:8080` on this Mac. `curl http://127.0.0.1:8787/health` checks the signaling service. Both servers bind to `127.0.0.1` by default; the phone cannot reach them yet. The signaling WebSocket has no pairing or authentication and **must not be exposed to a public network**.

Run local checks:

```sh
npm test --prefix services/signaling
npm test --prefix apps/phone-web
git diff --check
```

Optional feasibility probes:

```sh
sh tools/run-h264-probe.sh
sh tools/webrtc-spike/run.sh
```

The H.264 command probe returned VideoToolbox errors `-12903` and `-12908` in this restricted command environment. The Xcode app encoded one synthetic 640 × 360 frame of 763 bytes. Its pinned WebRTC package created a sender and encoded 417 synthetic frames in a 30-second iPhone Safari connection. On 12 December 2026 the owner confirmed visible moving video on the iPhone (221 frames encoded in 30 seconds).

## Status

See `docs/phase-1-status.md` and `docs/phase-0-status.md`. A fresh GitHub clone builds and passes the local Node checks. Phase 0 remains open until captured screen frames play on the owner's real phone and latency and CPU are recorded. Later phases add authenticated pairing, internet access, input, files, and clipboard.
