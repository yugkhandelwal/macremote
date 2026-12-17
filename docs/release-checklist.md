# Release checklist

Go through this before telling yourself a build is done. Steps marked **(owner)** need the real iPhone.

## Automated

- [ ] `tools/test-mac.sh`: shared-folder safety checks pass.
- [ ] `npm test --prefix apps/phone-web` and `npm test --prefix services/signaling` pass.
- [ ] `git diff --check` is clean.
- [ ] `tools/install.sh --check`: the Release build compiles, is signed by MacRemote Local Signing with the certificate pinned, and has its icon and usage text.
- [ ] `tools/make-dmg.sh` builds `dist/MacRemote-<version>.dmg`. Opening it shows the drag-to-Applications window with the background, both icons and the disk icon.
- [ ] No relay address, account id, key or personal detail is in the diff: `git diff | grep -iE 'workers\.dev|account_id|BEGIN .*KEY'` shows only placeholders.

## Mac app (test mode)

Run the Xcode build with `MACREMOTE_SHARE_TEST=1`. It uses its own settings and storage, a synthetic picture, and logs input instead of performing it.

- [ ] With `MACREMOTE_SETUP=1`, only the setup window opens, with no main window and no menu bar item. Finishing setup opens the main window, and closing setup early quits.
- [ ] Setup responds at every step: permissions update live, the relay check reports success and failure, and a pairing code appears.
- [ ] The main window shows each state correctly: off, connecting, ready, pairing, and a connected phone with elapsed time.
- [ ] Settings changes stick after a relaunch. Changing the relay address reconnects.
- [ ] Closing the main window leaves the menu bar icon, and the Dock icon goes away. The menu bar item turns remote access on and off, pairs, disconnects, opens the window and quits.
- [ ] A local relay (`npx wrangler dev --port 8787 --ip 127.0.0.1`) and a browser tab pair, connect, send a tap, list files, and switch between the display and a window with **Screen**.

## On the real devices (owner)

- [ ] Install with `tools/install.sh`. Screen Recording and Accessibility are still allowed, and **Test Control** passes.
- [ ] Connect from the Home Screen app on home Wi-Fi, then on mobile data. Note the route and how quickly it reconnects.
- [ ] Tap, drag, scroll, type, Copy and Paste.
- [ ] **Screen:** switch to a window, move and resize it on the Mac and check that the phone follows, then close it and check that the phone returns to the display.
- [ ] Download a file and upload a photo.
- [ ] **Phone View:** use it in Finder, Safari and one other app. Keep it only if it beats zooming.
- [ ] **Privacy Curtain:** the Mac's displays go black, the phone still sees the real screen and no curtain, and disconnecting locks the Mac. Try it with two displays.
- [ ] **External Display:** turn it on in •••, drag a window from the Mac to the phone, and click and type in it from the phone. Text is sharp. Turn the phone both ways. Switch it off and check that the window is back on the Mac. Leave the phone alone while working on the Mac for longer than the idle time: it stays connected and its screen stays on.
- [ ] **Tell Me When:** start a watch, close the phone app, change that part of the screen, and check that the notification arrives.
- [ ] **Open & Run:** open an app, run a Shortcut, lock the Mac.
- [ ] **Desktops & Windows:** with two desktops and a full-screen app, swipe both ways with three fingers, jump from the first to the last, and bring up a window from another desktop.
- [ ] **Mac Sound:** play music, with the phone's silent switch on and off, and after a phone call.
- [ ] Switch to mobile data during a large download and a large upload. Both finish.
- [ ] Update from the previous version in **Settings**. Permissions and pairings stay.
- [ ] Restart the Mac. MacRemote opens at login with remote access on, and the phone connects without touching the Mac.
- [ ] Leave a session open for an hour. Check the picture and input still respond, and note the Mac's CPU and memory in Activity Monitor.
- [ ] Record the macOS, iOS and Safari versions in `docs/test-matrix.md`.
