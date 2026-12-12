# Phase 6 status: a polished, always-available Mac app

Goal: make MacRemote an app you install once and forget. Add first-run setup that gets every permission working, a menu bar presence, a picker for what the phone shows, and release docs and checks.

## Built (12 December 2026)

- **New main window (SwiftUI):**
  - The header has the app icon, a live status line, Activity Log and Settings buttons, and the Remote access switch.
  - Below it, one status panel shows what's happening now:
    - setup needed, off, connecting, or ready
    - pairing, with the code, three steps and a countdown
    - a connected phone, with Viewing or Controlling, what's shown, the route, the elapsed time and **Disconnect**
  - Grouped sections list paired phones (connected badge, removal with confirmation) and shared folders (with the whole-Mac warning). Sharing the whole Mac sits behind the **Share…** menu rather than beside the folder button.
  - Permissions show on the main window only when one needs attention.
- **First-run setup:** Welcome, Screen Recording, Control, Relay, Your iPhone, Ready.
  - Permissions turn green as soon as they're granted.
  - The control step tests that macOS really applies Accessibility, and explains the fix when it doesn't.
  - The relay step checks the address answers.
  - The last step offers Open at Login and Keep awake.
  - Setup opens on first run, or whenever the relay address is missing. **Settings › Setup** reopens it.
- **Settings:**
  - General: Open at Login, Turn on remote access at launch, Keep running in the menu bar, Keep the Mac awake.
  - Connection: the relay address, with **Check and Use**.
  - Privacy: idle timeout of 10, 30, 60 or 120 minutes, and the activity log.
  - Permissions: Screen Recording and Accessibility, each with its fix or test.
  - About: the setup assistant and the version.
  - The relay address moved out of `defaults write` and into the app. The `ServerURL` default is still read, so existing installs keep working.
- **Always available:**
  - A menu bar icon shows off, ready or connected. Its menu has the status, Disconnect, the whole-Mac warning, Remote Access, Pair a Phone…, Open, Settings, Activity Log and Quit.
  - Closing the window keeps MacRemote running in the menu bar, without a Dock icon.
  - Open at Login uses the system login items list.
  - Remote access turns on at launch, and the Mac stays awake while it's on.
  - MacRemote reconnects right after the Mac wakes.
  - Only one copy runs at a time.
- **App icon:** a white laptop-and-phone outline on a deep blue macOS tile. `tools/make-icons.swift` draws the Mac icon and the phone's Home Screen icons from the same design.
- **Screen and window picker:**
  - A **Screen** button on the phone lists the Mac's displays and its app windows.
  - Choosing a window shows only that window and brings it to the front.
  - Taps and drags map onto the window, which the Mac follows as it moves or resizes.
  - If the window closes, the Mac returns to the main display and the phone says so.
  - Any connected phone can choose, including a view-only one.
- **Release:**
  - `tools/install.sh` builds Release, checks the signature, certificate pin, icon and usage text, and installs in Applications. `--check` builds and checks without installing.
  - New docs: `docs/install.md`, `docs/troubleshooting.md` and `docs/release-checklist.md`.

## Production clean-up

- The Mac window lost its duplicate status line, the extra Activity Log button and repeated Pair buttons. Explanatory footers were cut to the one that matters, and developer hints like `tools/install.sh` and the build time are gone from the app.
- The phone no longer shows resolution, frame rate and bitrate while connected. Those numbers still go to the Mac's log. Only a view-only notice appears.
- Picture quality (Sharp or Fast) moved from the phone's top bar into **Screen › Picture**, leaving the top bar with Screen, Files, Copy, Paste and Disconnect.

## Onboarding once, and an installer

- **Setup runs once.** On first launch, only the setup assistant opens. The main window and menu bar item appear when it's finished, and closing setup early quits. Copies that already have a relay address count as set up. Steps slide in the direction you're moving, or fade with Reduce Motion. A pairing request during setup appears on the setup window.
- **Installer:** `tools/make-dmg.sh` builds a universal (Apple silicon and Intel) Release app into `dist/MacRemote-<version>.dmg`, about 15 MB. The disk opens to a drag-to-Applications window with a background drawn by `tools/dmg-background.swift`, the app icon, the Applications folder, a first-open hint and the MacRemote disk icon.
- **Guides:** `docs/setup-guide.md` covers installing from the DMG, the one-time Open Anyway step, setup and pairing the iPhone. `docs/sharing.md` explains how to share the app and the relay.

## README

The README shows the real app: Mac windows captured with ScreenCaptureKit and phone screens from the phone page, using test mode with demo data only (a demo folder, an example relay address and a drawn demo desktop). Test mode accepts `MACREMOTE_TEST_IMAGE` (a still picture to send instead of bars) and `MACREMOTE_SNAPSHOT` (a folder it reads capture commands from). Images are in `docs/images`.

## Verified locally

- Debug and Release builds succeed with no Swift warnings. `tools/install.sh --check` passes: signed by MacRemote Local Signing, certificate pinned, version 0.6.0.
- `tools/test-mac.sh`: 33 checks pass. `npm test --prefix apps/phone-web`: 6 of 6.
- Test mode with a fresh state, a local relay and a browser tab:
  - Setup opened on first run.
  - The phone paired and connected, and a tap reached the Mac (`input left down/up`).
  - **Screen** listed the test display and window. It switched to the window and back, the activity log recorded the switch, and the "showing now" mark followed.
- The main window, Settings and Setup were checked from pictures the test build saves of its own windows (`MACREMOTE_SNAPSHOT`, test mode only).

## Not verified yet (owner)

- Real window capture. Test mode uses a synthetic picture, so choosing, following and closing a real window is untested on this Mac.
- Open at Login and the restart test, which need the app installed with `tools/install.sh`.
- The menu bar icon and menu on the real Mac.
- An hour-long session on the iPhone, with CPU and memory noted.

The full list is in `docs/release-checklist.md`.

## Data channel messages

The `sources` and `source` messages are listed in `packages/protocol/README.md`.
