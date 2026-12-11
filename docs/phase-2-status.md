# Phase 2 status: local input

Goal: use the Mac from the phone over home Wi-Fi with pointer, clicks, scroll, typing, modifiers and shortcuts, and never leave input stuck after a disconnect.

## Using it

Start sharing as in `docs/phase-1-status.md`. When a phone connects, the Mac asks **Don't Allow**, **View Only** or **Allow Control**. Control also needs MacRemote turned on in System Settings → Privacy & Security → Accessibility; until it is, the phone gets view only.

| On the phone | On the Mac |
| --- | --- |
| Drag one finger (Trackpad mode) | Move the pointer |
| Tap | Click; tap twice for a double-click |
| Hold, then drag | Click and drag |
| Two-finger tap | Right-click |
| Two-finger drag | Scroll |
| **Touch** mode, tap | Click where you tapped |
| **Type** | Phone keyboard types on the Mac |
| ⌘ ⌥ ⌃ ⇧, then a key or tap | Shortcut, such as ⌘ then C to copy |
| esc, tab, arrows, ⌫, ⏎ | Those keys |

## Safety

- Input runs only for a phone you chose **Allow Control** for, and only during that connection. Choosing **View Only** ignores all input.
- A held mouse button is released when the connection or its control channel closes, including when the phone leaves the page or drops off Wi-Fi.
- Keys are sent as complete presses, so a disconnect cannot leave a key or modifier held down.
- Messages are size-limited, rate-limited to 400 per second, and clamped to the main display.

## Verified (12 December 2026)

In log-only test mode (`MACREMOTE_SHARE_TEST=1`), simulated touches from a desktop browser produced the expected Mac events: tap, double and triple tap, trackpad move, two-finger right-click, two-finger scroll, hold-and-drag, ⌘C, Unicode text, Backspace, Return, and Touch-mode taps. Reloading the page mid-drag released the button.

On the same day the owner confirmed control of the real Mac from the iPhone 13 Pro Max in Safari over home Wi-Fi.

The first attempt was view-only: Accessibility was granted after the phone was approved, and the Mac's warning was overwritten by the frame-rate status within seconds. The phone now shows "View only" in that case.

## Remaining for Phase 2 exit

- Owner check that a disconnect mid-drag leaves nothing stuck on the real Mac (verified only in log-only mode so far).
- Keep the Mac's "allow Accessibility" warning visible instead of letting the frame-rate status replace it. This needs a rebuild, which re-asks for permissions.

## Known limits

- Main display only. Pinch-to-zoom and the three-finger shortcut are Phase 4.
- Shortcuts with ⌘, ⌥ or ⌃ use the US key layout for letters and symbols.
- Without a signing certificate, Accessibility and Screen Recording may need to be granted again after each rebuild.
