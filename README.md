<p align="center">
  <img src="apps/phone-web/public/icons/icon-192.png" width="96" alt="MacRemote icon">
</p>

<h1 align="center">MacRemote</h1>

<p align="center">See and use your Mac from your iPhone, at home or anywhere with a connection.<br>
A native Mac app, a Home Screen web app, and a free relay on Cloudflare: no subscriptions, no router changes.</p>

<p align="center">
  <img src="docs/images/hero.png" width="860" alt="The MacRemote window on a Mac with an iPhone in landscape showing and controlling the Mac's screen">
</p>

<p align="center">
  <a href="https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg"><b>Download MacRemote 0.7.0 for Mac</b></a>
  &nbsp;·&nbsp; macOS 15 or later · Apple silicon and Intel · about 15 MB
  <br>
  <a href="https://github.com/yugkhandelwal/macremote/releases">All versions and release notes</a>
  &nbsp;·&nbsp; <a href="docs/setup-guide.md">Setup guide</a>
  &nbsp;·&nbsp; <a href="https://macremote-by-yug.vercel.app">Website</a>
</p>

## What you can do

| | |
| --- | --- |
| **See the screen, live** | The Mac's real Retina pixels, encoded as H.264 at up to 60 frames a second and sent straight to your phone. |
| **Click, scroll and type** | Drag to move the pointer and tap to click, with Trackpad or Touch pointer modes, pinch to zoom, a full keyboard, and a key bar with ⌘ ⌥ ⌃ ⇧, arrows, esc, tab and F1–F12. |
| **Show one window** | Pick any display or a single app window. A window fills the phone, follows moves and resizes, and taps land inside it. |
| **Copy and paste** | **Copy** brings what's selected on the Mac to your phone in one tap; **Paste** sends your phone's clipboard to the Mac. |
| **Move files** | Browse folders you share, download to the phone (Save to Files or Photos), and upload from it. |
| **Use it from anywhere** | Home Wi-Fi or mobile data. The Mac connects out to your relay, so there's nothing to open on your router. |
| **Stay in control** | Only phones you pair and approve can connect, as **view only** or with **control**. Sessions end after a period without use, and an activity log records every connection. |

## The phone

<p align="center">
  <img src="docs/images/phone-tour.png" width="820" alt="Three iPhone screens: pairing, choosing a display or window, and browsing shared files">
</p>

The phone app is a web page you add to your Home Screen, so there's no App Store install. Turn the phone sideways for the full picture, with the key bar along the bottom:

<p align="center">
  <img src="docs/images/phone-control.png" width="720" alt="The phone in landscape showing the Mac's desktop with the Screen, Files, Copy and Paste buttons and the key bar">
</p>

- **Top bar:** Screen (display, window and Sharp or Fast picture), Files, Copy, Paste and Disconnect. It fades while you work, so the Mac's screen stays clear.
- **Key bar:** Type opens the keyboard. Trackpad switches between moving the pointer and tapping where you point. Modifier keys stay pressed for the next key or click.
- **Reconnects by itself:** when you switch from Wi-Fi to mobile data, or come back to the app.
- **Updates itself:** the app reloads when a new version of the phone page is deployed.

## The Mac app

<p align="center">
  <img src="docs/images/mac-home.png" width="520" alt="The MacRemote main window showing a connected phone, paired phones and shared folders">
  <img src="docs/images/mac-settings.png" width="400" alt="MacRemote Settings with General, Connection, Permissions and Privacy sections">
</p>

- **Main window:** what's happening now, such as a phone connected, what it's showing, the route and the time. It also lists your paired phones and shared folders. **Remote access** at the top right turns everything on or off.
- **Menu bar:** close the window and MacRemote keeps running in the menu bar. The icon shows off, ready or connected, and its menu covers the everyday actions.
- **Settings:**
  - Open at login, turn on at launch, keep the Mac awake.
  - The relay address, with a check that it answers.
  - Screen Recording and Accessibility, each with a fix or test button.
  - Idle timeout and the activity log.
- **Shared folders:** phones see only folders you choose. Sharing the whole Mac is possible but sits behind an extra menu and a warning, and both the Mac and the phone show a warning while it's on.

### Setup, once

On first launch, a setup assistant gets every permission working before the main window appears. It never shows again unless you open it from Settings.

<p align="center">
  <img src="docs/images/setup-steps.png" width="900" alt="Four steps of the setup assistant: Welcome, Screen Recording, Pair your iPhone and Ready">
</p>

Steps: Welcome → Screen Recording → Control (Accessibility, with a live test) → Relay address → Pair your iPhone → Ready (Open at Login).

## How it works

```mermaid
flowchart LR
    phone["iPhone<br/>Home Screen web app"]
    relay["Your relay<br/>Cloudflare Worker, free plan"]
    mac["Mac<br/>MacRemote app"]
    mac -- "stays connected, signed in with its own key" --> relay
    phone -- "signed hello" --> relay
    relay -- "passes the signed offer and answer" --> phone
    phone <== "encrypted WebRTC: screen, input, clipboard, files" ==> mac
```

- **Pairing** happens once, by scanning a QR code on the Mac. The phone and the Mac exchange P-256 keys. After that, every session is signed by both sides, so a relay can't pretend to be either one.
- **The relay** only introduces the two devices. It never sees the picture, your typing, the clipboard or files: those flow directly between the phone and the Mac, encrypted by WebRTC.
- **The Mac** captures with ScreenCaptureKit, encodes with the hardware H.264 encoder, and applies input through macOS Accessibility.

More detail: [architecture](docs/architecture.md), [threat model](docs/threat-model.md), [protocol](packages/protocol/README.md).

## Install

### Download

| File | Version | For |
| --- | --- | --- |
| [**MacRemote.dmg**](https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg) | 0.7.0 | macOS 15 Sequoia or later, Apple silicon and Intel (universal) |

**New in 0.7.0:** the Mac's key moves into its Secure Enclave (no more keychain password prompts), pairing shows a matching code on both screens, a banner and ⌃⌥⌘D show and end a session on the Mac, and the phone app gets a new layout for portrait and landscape, a ••• menu with volume, brightness and music controls, working Delete and Return while typing, and an optional Face ID lock. After updating from 0.6.0, pair your phone once more.

The repository is private, so the download works for people signed in to GitHub with access to it. To give the app to someone without access, send them the DMG directly; see [docs/sharing.md](docs/sharing.md). Each release lists the file's SHA-256 checksum, so you can check a copy with `shasum -a 256 MacRemote.dmg`.

### What you need

- A Mac with **macOS 15 Sequoia or later**, Apple silicon or Intel.
- An **iPhone** with Safari.
- A **relay address**: your own (free, see [install.md](docs/install.md)) or one someone shares with you.

### On the Mac

<p align="center">
  <img src="docs/images/dmg-window.png" width="560" alt="The MacRemote disk image window with an arrow from the app to the Applications folder">
</p>

1. [Download MacRemote.dmg](https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg) from the [latest release](https://github.com/yugkhandelwal/macremote/releases/latest). Open it and drag **MacRemote** onto **Applications**.
2. Open MacRemote. The first time, macOS says it can't check the app, because it isn't distributed through Apple. Go to **System Settings › Privacy & Security** and click **Open Anyway**. You only do this once.
3. Follow the setup assistant.

### On the iPhone

1. In Safari, open your relay address and tap **Share › Add to Home Screen**.
2. Open **MacRemote** from the Home Screen and tap **Scan Pairing Code**.
3. Point the camera at the code on the Mac, then choose **Allow Control** or **View Only** on the Mac.

The full walkthrough for someone new is in **[docs/setup-guide.md](docs/setup-guide.md)**. To give the app to someone else, see **[docs/sharing.md](docs/sharing.md)**.

## Build from source

Requirements:
- Xcode 16 or later.
- Node.js (see `.nvmrc`).
- A free Cloudflare account for the relay.

```sh
tools/make-signing-cert.sh            # once: the stable signing certificate that keeps permissions across updates
tools/install.sh                      # build Release, check the signature, install in /Applications
tools/make-dmg.sh                     # build dist/MacRemote-<version>.dmg to share
```

Relay and phone page:

```sh
cd services/signaling
npm ci
npx wrangler login
npx wrangler deploy                   # prints your relay address
```

For development, open `apps/mac-agent/MacRemote/MacRemote.xcodeproj` and run the `MacRemote` scheme. Setting `MACREMOTE_SHARE_TEST=1` gives you test mode: separate settings and storage, a synthetic picture, and input that's logged instead of performed. Use it with a local relay (`npm run dev --prefix services/signaling`).

Tests and checks:

```sh
tools/test-mac.sh                     # shared-folder path safety (33 checks)
npm test --prefix apps/phone-web      # pairing signatures, QR parsing, file chunks
npm test --prefix services/signaling  # relay
tools/install.sh --check              # Release build and signature checks, installs nothing
```

Before calling a build done, go through [docs/release-checklist.md](docs/release-checklist.md).

## Project layout

| Path | What's there |
| --- | --- |
| `apps/mac-agent/MacRemote` | The macOS app: SwiftUI windows in an AppKit shell, ScreenCaptureKit capture, WebRTC, input, files |
| `apps/phone-web/public` | The phone's Home Screen web app |
| `services/signaling` | The Cloudflare Worker relay, which also serves the phone page |
| `packages/protocol` | Relay and data channel message formats |
| `tools` | Install, DMG, icon and signing scripts, plus the Mac checks |
| `docs` | Setup and sharing guides, troubleshooting, architecture, threat model, and phase status files |

## Privacy and security

- Pairing needs physical access to the Mac's screen. Each pairing code works once and expires after 5 minutes.
- Every phone needs the owner's approval, and can be removed at any time.
- The Mac's identity key lives in the login keychain.
- File access is limited to shared folders. Names like `..`, hidden files, and links that lead outside the folder are refused.
- Nothing is recorded but connection and transfer events. The activity log never holds screen content, typing, clipboard text or file contents.

Questions and fixes: [docs/troubleshooting.md](docs/troubleshooting.md).

## Credits

The phone app includes [jsQR](https://github.com/cozmo/jsQR) 1.4.0 (Apache-2.0) for scanning the pairing code. The Mac app uses the [WebRTC](https://webrtc.org) framework.
