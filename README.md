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
  <a href="https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg"><b>Download MacRemote 0.9.3 for Mac</b></a>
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
| **External Display** | Make the phone one more display of your Mac, in the phone's own shape. Drag windows onto it; turn the phone and the display turns too. |
| **Copy and paste** | **Copy** brings what's selected on the Mac to your phone in one tap; **Paste** sends your phone's clipboard to the Mac. |
| **Move files** | Browse folders you share, download to the phone (Save to Files or Photos), and upload from it. Previews show in the list, and a transfer cut off by a lost connection continues where it stopped. |
| **Phone View** | The buttons, lists and fields of the window in front, redrawn at phone size, so you don't have to zoom. |
| **Tell Me When** | Mark part of the screen and put the phone away. It gets a notification when that part changes, or stops changing. |
| **Picture sharpness** | Automatic follows the network. Sharp sends what the phone can show and every pixel when you zoom in, Full always sends every pixel, and Fast trades detail for less delay on mobile data. |
| **Hide Screen** | Cover the Mac's own display while you work from the phone (Privacy Curtain). The Mac locks when you disconnect. |
| **Open and run** | All your Mac's apps in a drawer, like on a phone: recent ones first, then A to Z, with search. Run a Shortcut or lock the Mac in one tap, and hear the Mac's sound on the phone. |
| **Use it from anywhere** | Home Wi-Fi or mobile data. The Mac connects out to your relay, so there's nothing to open on your router. |
| **Stay in control** | Only phones you pair and approve can connect, as **view only** or with **control**. Sessions end after a period without use, and an activity log records every connection. |

## The phone

<p align="center">
  <img src="docs/images/phone-tour.png" width="820" alt="Four iPhone screens: pairing, the control panel, desktops and windows, and shared files">
</p>

The phone app is a web page you add to your Home Screen, so there's no App Store install. It opens from a copy saved on the phone, so it starts at once on a slow network, and it uses the same colours and status words as the Mac app. Turn the phone sideways for the full picture, with the keys in a rail at the side:

<p align="center">
  <img src="docs/images/phone-control.png" width="720" alt="The phone in landscape showing the Mac's desktop, with the key rail on the right">
</p>

- **••• control panel:** volume and brightness sliders, music, Copy and Paste, every feature, Lock and Disconnect, with the Mac still in view above it. Hiding the key bar, the Face ID lock and your Macs are in its **Settings**.
- **Several Macs:** pair one phone with more than one Mac that uses the same relay, and switch between them in ••• → Settings → Your Macs.
- **Key bar:** Type opens the keyboard. Trackpad switches between moving the pointer and tapping where you point. Modifier keys stay pressed for the next key or click.
- **Reconnects by itself:** when you switch from Wi-Fi to mobile data, or come back to the app.
- **Updates itself:** the app reloads when a new version of the phone page is deployed.

<p align="center">
  <img src="docs/images/phone-tour-more.png" width="820" alt="Four more iPhone screens: Open and Run with the Mac's apps, Phone View of a Finder window, Tell Me When with part of the screen marked, and Display with the sharpness choices">
</p>

- **Open & Run:** the Mac's apps in a drawer, recent and open ones first, then A to Z, plus your Shortcuts.
- **Phone View:** the window in front, its buttons, lists and switches redrawn at phone size. Switches use the iPhone's own switch, with its haptic tick.
- **Tell Me When:** mark part of the screen, choose *It changes* or *It stops changing*, and put the phone away.
- **Display:** pick a display or a single window, and how sharp the picture should be.

## The Mac app

<p align="center">
  <img src="docs/images/mac-home.png" width="460" alt="The MacRemote window: a sidebar with Overview, Phones, Shared Files and Settings, and an Overview showing a phone controlling the Mac">
  <img src="docs/images/mac-settings.png" width="460" alt="MacRemote Settings, a page in the same window, with General, Connection and Permissions sections">
</p>

- **One window, four pages:** **Overview** shows what's happening now (a phone connected, what it's showing, the route and the time), **Phones** lists paired phones, **Shared Files** lists shared folders, and **Settings** opens in the same window. The **Remote access** switch at the bottom of the sidebar turns everything on or off.
- **Menu bar:** close the window and MacRemote keeps running in the menu bar. The icon shows off, ready or connected, and its menu covers the everyday actions.
- **Settings:**
  - Open at login, turn on at launch, keep the Mac awake.
  - The relay address, with a check that it answers.
  - Screen Recording and Accessibility, each with a fix or test button.
  - Idle timeout and the activity log.
  - Check for updates and install them. Checking every day is off until you turn it on.
- **Shared folders:** phones see only folders you choose. Sharing the whole Mac is possible but sits behind an extra menu and a warning, and both the Mac and the phone show a warning while it's on.

### Setup, once

On first launch, a setup assistant gets every permission working before the main window appears. It never shows again unless you open it from Settings.

<p align="center">
  <img src="docs/images/setup-steps.png" width="900" alt="Four steps of the setup assistant: Welcome, Screen Recording, Pair your iPhone and Ready">
</p>

Steps: Welcome → Screen Recording → Control (Accessibility, with a live test) → Relay address → Pair your iPhone → Ready (Open at Login).

## How you use it

1. **Install once.** Drag MacRemote into Applications and open it. The setup assistant gets Screen Recording and Accessibility working, checks your relay address and shows a pairing code.
2. **Add the phone app.** On the iPhone, open the relay address in Safari and tap **Share › Add to Home Screen**.
3. **Pair.** Open MacRemote on the phone, tap **Scan Pairing Code** and point it at the Mac. Both screens show the same six digits; on the Mac, choose **Allow Control** or **View Only**. The code works once and expires after 5 minutes.
4. **Connect.** From then on, opening the phone app connects by itself, at home or on mobile data. The Mac shows who is connected and for how long, and a banner while the session runs.
5. **Use it.** Drag to move the pointer and tap to click, open the keyboard with **Type**, and turn the phone sideways for the full picture. Everything else is in the **•••** control panel: Copy and Paste, sound, Hide Screen, the app drawer, Files, Phone View, Tell Me When, Display and Lock Mac.
6. **End it.** Tap **Disconnect**, close the app, or press ⌃⌥⌘D on the Mac. Sessions also end after 30 minutes without use, and the activity log records each one.

## How it works

```mermaid
flowchart LR
    phone["iPhone<br/>Home Screen web app"]
    relay["Your relay<br/>Cloudflare Worker, free plan"]
    mac["Mac<br/>MacRemote app"]
    mac -- "stays connected, signed in with its own key" --> relay
    phone -- "signed hello" --> relay
    relay -- "passes the signed offer, TURN servers and answer" --> phone
    phone <== "encrypted WebRTC: screen, input, clipboard, files" ==> mac
```

- **Pairing** happens once, by scanning a QR code on the Mac. The phone and the Mac exchange P-256 keys. After that, every session is signed by both sides, so a relay can't pretend to be either one.
- **The relay** only introduces the two devices, and serves the phone app. The TURN servers it hands out are signed by the Mac before the phone uses them, so nothing in between can swap them.
- **The connection:** the relay never sees the picture, your typing, the clipboard or files: those flow directly between the phone and the Mac, encrypted by WebRTC.
- **The Mac** captures with ScreenCaptureKit, encodes with the hardware H.264 encoder, and applies input through macOS Accessibility.

More detail: [architecture](docs/architecture.md), [threat model](docs/threat-model.md), [protocol](packages/protocol/README.md).

## Install

### Download

| File | Version | For |
| --- | --- | --- |
| [**MacRemote.dmg**](https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg) | 0.9.3 | macOS 15 Sequoia or later, Apple silicon and Intel (universal) |

**New in 0.9.3:** External Display, which makes the phone an extra screen for the Mac's windows, and much less delay: about a third of what it was in tests on one Mac with a moving picture. Sharp sends what the phone can show, and every pixel when you zoom in. If you run your own relay, deploy it again to get the new phone app. External Display hasn't been fully tested on a real iPhone yet.

**New in 0.9.2:** volume and brightness sliders on the phone that show the Mac's real levels, and sharper app icons. The phone app is redesigned: one control panel, an app drawer, pages that follow your finger, and text that follows the phone's text size. It opens at once, even on a slow network. If you run your own relay, deploy it again to get the new phone app. The redesign has been tested in a browser and a simulated iPhone.

**New in 0.9.1:** Desktops & Windows, to move between desktops and full-screen apps with a tap or a three-finger swipe; Mac Sound that keeps up on mobile data; and a new Tell Me When page. Switching desktops has only been tested with a stand-in so far. Update from 0.9 in **Settings**.

**New in 0.9.0:** Phone View, Tell Me When, Privacy Curtain, Open & Run, Mac Sound, several Macs on one phone, transfers that resume, updates inside the app, and steadier reconnecting. Some of these have only been tested with stand-ins so far; [docs/improvement-plan.md](docs/improvement-plan.md) lists which. Updating from 0.8.0 keeps your pairing.

Anyone can download it from the link above, or you can send someone the DMG directly; see [docs/sharing.md](docs/sharing.md). Each release lists the file's SHA-256 checksum, so you can check a copy with `shasum -a 256 MacRemote.dmg`.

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
tools/test-mac.sh                     # file safety, signatures, push, updater and more (67 checks)
npm test --prefix apps/phone-web      # signatures, QR parsing, file chunks, input and more (52 tests)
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
- The Mac's identity key lives in its Secure Enclave and can't be copied off the Mac.
- File access is limited to shared folders. Names like `..`, hidden files, and links that lead outside the folder are refused.
- Tell Me When notifications go from the Mac through your phone's own push service (Apple's, on an iPhone), encrypted so only your phone can read them. They never say what was on the screen.
- Updates inside the app come from this repository's releases, and install only if they're signed with the same certificate as the app you have.
- The relay serves the phone app, so whoever can deploy to its Cloudflare account could change it. If you run your own, protect that account with two-factor sign-in; see [SECURITY.md](SECURITY.md).
- Nothing is recorded but connection and transfer events. The activity log never holds screen content, typing, clipboard text or file contents.

Questions and fixes: [docs/troubleshooting.md](docs/troubleshooting.md).

## Credits

The phone app includes [jsQR](https://github.com/cozmo/jsQR) 1.4.0 (Apache-2.0) for scanning the pairing code. The Mac app uses the [WebRTC](https://webrtc.org) framework.
