# MacRemote

Personal Mac remote-control app. Phase 5 is in progress: besides viewing and controlling the Mac from any network, a paired iPhone with control can browse, download and upload files in folders the owner shares. See `docs/phase-5-status.md`. This is one Git repository containing the macOS Xcode app, a phone web viewer scaffold, a local signaling scaffold, and protocol documentation. Remote control is **not available yet**.

## Layout

- `apps/mac-agent/MacRemote/MacRemote.xcodeproj`: macOS AppKit app and native capability checks.
- `apps/phone-web/public`: the phone page.
- `services/signaling`: Cloudflare Worker relay that also serves the phone page.
- `packages/protocol`: relay and input message formats.
- `docs`: project plans, architecture, threat model, test matrix, decisions, and spike results.

## Requirements

- macOS 15 or later, Xcode 16 or later for the ScreenCaptureKit API path used here.
- Node.js 26.3.0 (see `.nvmrc`). The relay uses Wrangler, pinned in `services/signaling/package-lock.json`; run `npm ci` there.
- A free Cloudflare account to host the relay and phone page.
- The owner's iPhone 13 Pro Max and Safari/Chrome for the WebRTC playback gate; exact OS and browser versions remain to be recorded in `docs/test-matrix.md`.

## Mac app

Open `apps/mac-agent/MacRemote/MacRemote.xcodeproj` in Xcode and run the shared `MacRemote` scheme on My Mac. Click **Turn On Remote Access**, then **Pair a Phone** and scan the code with the phone. The Mac connects out to a relay; nothing on your router changes. Set the relay address with:

```sh
defaults write com.yugkhandelwal.MacRemote ServerURL https://macremote.<your-subdomain>.workers.dev
```

The project signs with **MacRemote Local Signing**, a self-signed certificate in your login keychain. Create it once with `tools/make-signing-cert.sh`. A stable signature keeps macOS's Screen Recording and Accessibility permissions across rebuilds; ad hoc signing loses them on every build.

Command-line build (into Xcode's own build folder, so Xcode and the command line run the same copy):

```sh
xcodebuild -project apps/mac-agent/MacRemote/MacRemote.xcodeproj \
  -scheme MacRemote -destination 'platform=macOS' \
  build
```

## Relay and phone page

The phone page includes jsQR 1.4.0 (Apache-2.0, `apps/phone-web/public/vendor`) for scanning the pairing code on iPhone, where Safari has no built-in QR decoder.

`services/signaling` is a Cloudflare Worker that serves the phone page (`apps/phone-web/public`) and relays connection setup. Run it locally with `npm run dev --prefix services/signaling` (after `npm ci` there), or deploy it with `npm run deploy --prefix services/signaling` after `npx wrangler login`.

Tests:

```sh
npm test --prefix services/signaling
npm test --prefix apps/phone-web
tools/test-mac.sh   # the Mac app's shared-folder safety checks
git diff --check
```

## Status

See `docs/phase-1-status.md` and `docs/phase-0-status.md`. A fresh GitHub clone builds and passes the local Node checks. Phase 0 remains open until captured screen frames play on the owner's real phone and latency and CPU are recorded. Later phases add authenticated pairing, internet access, input, files, and clipboard.
