# MacRemote improvement plan

Written 17 December 2026 from a code audit, tests against a local relay, and the Mac's own activity log. It joins two pieces of work: making the existing features dependable, and giving the Mac app and the phone app one considered interface. It extends [`project-plan.md`](project-plan.md) and [`ui-review.md`](ui-review.md). The look is defined in [`apps/mac-agent/DESIGN.md`](../apps/mac-agent/DESIGN.md) and stays: cool graphite, porcelain, cobalt, drawn hardware.

**Order.** Reliability comes before appearance, because a beautiful screen that says the wrong thing is worse than a plain one. Each step must leave every working feature working.

| Step | Goal | Priority |
| --- | --- | --- |
| 1. Dependable | Nothing silently fails, and every failure says what to do | Now |
| 2. Interface | One design language, purposeful motion, no dead ends | Now |
| 3. Instant | Pointer and reconnect feel local | Next |
| 4. Unique | Phone View, Tell Me When, Privacy Curtain | Prototype first |
| 5. Every day | Shortcuts, sound, several Macs, resumable transfers | Later |

## Status, 17 December 2026

All five steps are written on the branch `polish-and-reliability`; nothing is released or deployed. "Tested" means checked end to end with a test build of the Mac app, a local relay and Chrome standing in for the phone.

- **Tested:** 1.1, 1.2, 1.3, 1.4, 1.7, 1.8, 1.11 and 2.1 to 2.10, plus 2.13's collapse.
- **Partly tested:** 1.5 (the message and retry; not waking a real display), 2.11 (changing access; not the menu by hand), 2.14.
- **Written, not tested:** 1.6, 1.9 against real clicks, 1.10, 2.12 (menu and drag and drop), 2.13's hover.
- **Not tested at all:** anything in the last section, which needs an iPhone.

Steps 3 to 5:

- **Tested:** the phone-drawn pointer, also with pointer messages dropped and delayed; Automatic switching to Fast; cut-off downloads and uploads of 250 to 300 MB continuing, and the upload's bytes matching; previews; choosing between Macs, with a made-up second one; the updater against good, altered, mislabelled and differently signed stand-in apps.
- **Tested with stand-ins, not the real thing:** Phone View (a pretend Finder window), Tell Me When (a pretend picture, no notification sent), Privacy Curtain, locking, opening apps and Shortcuts (the test app only says what it would do), Mac Sound (a test tone).
- **Not tested:** notifications arriving on a phone, the curtain staying out of the picture, the real app updating itself, and the owner's choice of a third app for Phone View.

## Design rules for this pass

- **Glass only floats.** Apple describes Liquid Glass as a layer for controls and navigation above content, and advises against stacking it. Pages, lists and cards stay solid.
- **Motion explains a change.** Things leave the way they came. Quick 180 ms (press, hover), standard 320 ms (sheets, pages), gentle 600 ms (art). Every motion can be interrupted and has a fade or no-motion form under Reduce Motion.
- **The picture is the product.** On the phone, nothing covers the Mac's picture unless the person asked for it or it's broken.
- **Status is a symbol and a word**, the same word on both devices, never colour alone.
- **Reach.** On the phone, main actions sit in the bottom third; targets are at least 44 pt.
- **Say it once, plainly.** Name the problem and the way out.

## Step 1. Dependable

| # | Existing problem | Change | How | Accepted when |
| --- | --- | --- | --- | --- |
| 1.1 | Two-finger tap (right-click) turns into a scroll if the fingers move 2 px | 8 px of travel before it counts as scrolling | `input.js`: measure from where both fingers landed | A tap with 1–6 px of jitter right-clicks; scrolling still works |
| 1.2 | After a network drop the phone says "Your Mac ended the session" and stops | Reconnect unless someone chose to end it | The Mac sends a reason with `ended`; the phone stops only for `stopped`, `off`, `idle` and `removed` | 20 s of suspension reconnects by itself; Disconnect on the Mac doesn't |
| 1.3 | With no usable route the phone loops on "Connecting…" for ever | Explain, offer the fix, retry less often | Count a never-connected attempt as a failure | The message names the network within 20 s |
| 1.4 | Folders of about 3,000 items show nothing, with no error | Send the list in pages; say when a folder is too long | `FileLink` splits replies; `files.js` joins them; requests time out | 4,500 files all appear |
| 1.5 | Connecting while the display sleeps or the lid is closed fails with "No capturable display" | Wake the display first; if there is none, say the lid may be closed and keep trying | `IOPMAssertionDeclareUserActivity`, then wait up to 4 s | Asleep display wakes; closed lid gives a clear message |
| 1.6 | If the display's resolution changes, taps land in the wrong place | Follow the display as a shown window is followed | `FrameSource` checks size once a second | Changing resolution mid-session keeps taps accurate |
| 1.7 | ⌘? and other shifted symbols do nothing; long text is cut at 256 characters | Send the base key with ⇧; send text in pieces | `input.js` | ⌘? reaches the Mac; 600 characters arrive complete |
| 1.8 | Double-tap in Touch mode needs both taps within about 2 px | The second tap reuses the first tap's position if it's close | `input.js` | Taps 15 px apart double-click |
| 1.9 | A click just after a move can use the pointer's old position | Remember the position last posted | `InputController` | Click events carry the moved-to point |
| 1.10 | The phone always says "30 minutes", whatever the setting | The Mac sends the real number | `ended {minutes}` | Text matches the setting |
| 1.11 | On a slow network the app waits on the network before drawing | Use the saved copy after 4 s, for the whole page at once | `sw.js` | Opens in about 4 s with a stalled server |

## Step 2. Interface

### Phone

| # | Existing problem | Proposed design and position | Behaviour and animation | How | Accepted when |
| --- | --- | --- | --- | --- | --- |
| 2.1 Connect screen | A centred stack of text. Every state looks alike, and buttons float mid-screen | Drawn Mac and iPhone joined by a line in the upper half, the state as the headline, one sentence, actions at the bottom in thumb reach | The line is dashed when off, travels while connecting, and is solid when ready. The screen opens into the picture | SVG art styled by `data-state` | Off, connecting, waiting and attention are distinguishable without reading |
| 2.2 Reconnecting | A short drop blanks the whole picture | The last picture stays, dimmed, under a small "Reconnecting…" capsule | Fades in 180 ms; becomes the full screen only after 12 s | Last frame held on a canvas; key bar dims in place | A short drop never moves the layout |
| 2.3 ••• menu | A long text list; appears with motion but vanishes; can't be dragged; on/off states are text | Header with the connection; Copy and Paste side by side; rows with icons; chevrons where a page opens; real switches; sound tiles; Disconnect last | Follows the finger and closes by drag, tap outside, ✕ or Esc; slides out the way it came | Shared `sheet.js` for every sheet; the page behind is inert; focus returns | Every open has a matching close; works by keyboard and VoiceOver |
| 2.4 Key bar | One-shot modifiers only; arrows and delete don't repeat; the mode button gives no hint | Same position. Double-tap a modifier to lock it (marked with a bar); hold arrows or ⌫ to repeat | Pressed state within a frame; the mode change explains itself in a toast | `input.js` | ⌘ can be held for several clicks; holding ⌫ deletes continuously |
| 2.5 Files | Blank while loading; no file types; no search; a browser pop-up asks about replacing | Breadcrumb under the title, type icons, a filter for long folders, placeholder rows, an in-app question | Folders push in from the right and pop back; rows press | Rows added in batches as you scroll | 4,500 files scroll smoothly and can be filtered |
| 2.6 Screen & Picture | Its own look; blank while asking | Same sheet, icons for displays and windows, tick on the current one | Choosing shows progress on that row | `screens.js` | Never an empty sheet |
| 2.7 Toasts | Same look for success and failure; cut off abruptly | Icon plus text under the top edge | Drops in, lifts out; a new message replaces the old | `toast(message, kind)` | Failure is recognisable without colour |
| 2.8 Gestures | Nothing teaches tap, two-finger tap, hold or pinch | A one-time sheet on the first control session | Standard sheet | `#guide` | Shown once |

### Added in 0.9.1

- **Mac Sound** is a compressed WebRTC track instead of plain samples: about 200 kbit/s instead of 1.5 Mbit/s. Measured through a pretend bad network with a test tone: 0.2% or less filled in at 5% packet loss, and at 1.2 Mbit/s. Not yet measured on a real mobile network.
- **Desktops & Windows:** desktops and full-screen apps as maps, and three-finger swipes. Reading them is checked on a real Mac; switching was tested with a pretend Mac only.
- **Tell Me When** is a page of its own with a copy of the picture; the part can be moved and resized.

### Mac

| # | Existing problem | Proposed design and position | Behaviour and animation | How | Accepted when |
| --- | --- | --- | --- | --- | --- |
| 2.9 Overview | The lower half is empty; "Controlling" is shown twice | **Recent activity** under the status card: the last few connections and transfers, with **Open Log** | New rows slide in from the top | Read the end of the activity log | The owner sees who connected without opening a file |
| 2.10 Relay trouble | "Connecting…" for ever, and a floating message on every retry | The status card says the relay can't be reached, why, and offers **Try Now** and **Connection Settings…** | Card content cross-fades; no repeated messages | `relayProblem` in the model | An unreachable relay is named within one retry |
| 2.11 Phone ••• menu | Only Remove. Changing access means pairing again | **Rename…**, **Allow Control** or **Make View Only**, then **Remove…**; last connected date on the card | Menu follows macOS; card lifts 1 pt on hover | `PairedPhone` gains editable fields; a connected phone reconnects with its new access | Access changes without a new code, and the log records it |
| 2.12 Shared folders | Only **Stop Sharing**; a mistake means finding the folder again | ••• on each row: **Show in Finder**, **Stop Sharing**; folders can be dropped on the page | Drop target outlines in the action colour; row highlights on hover | `dropDestination` | Dragging a folder in shares it; files are refused with a reason |
| 2.13 Session banner | A wide banner stays over the menu bar area for the whole session | Full size on arrival, then a small capsule with the live dot and phone name; hover brings back **Disconnect** | Collapses after 5 s; expands in 320 ms | SwiftUI state in a fixed-size panel | Always visible, never in the way, ends in one click |
| 2.14 Messages | A disconnect shows a green tick | Disconnected and off use a neutral symbol | As now | `HUDMessage` | Symbol matches meaning |

## Step 3. Instant

Draw the pointer on the phone so it moves before the picture does; send pointer moves on a channel that never waits for lost ones; choose Sharp or Fast from measured conditions; document the backup (TURN) route. **Accepted when** pointer movement is visible within one frame, and a lossy network doesn't cause pointer jumps.

## Step 4. Unique

- **Phone View:** the front window's controls, redrawn at phone size through Accessibility. Try Finder, Safari and one app the owner picks. Continue only if it's clearly better than zooming.
- **Tell Me When:** watch part of the screen and notify the phone when it changes.
- **Privacy Curtain:** cover the Mac's own display during a session.

## Step 5. Every day

Run a Shortcut, open an app or lock the Mac in one tap; Mac sound; several Macs; transfers that resume, with photo previews; updates inside the Mac app.

## Compatibility

The phone page comes from the relay and the Mac app is installed separately, so either can be newer. New message fields are optional. An `ended` with no reason (older Mac) still stops the phone, and a file list without `more` (older Mac) is complete.

## What needs a real iPhone

Chrome on this Mac stands in for Safari in tests. Before a release, check on an iPhone: the keyboard and dictation, sheet dragging, Face ID, the held picture while reconnecting, mobile data, and connecting with the Mac's display asleep and its screen locked.

## Sources

[Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass.md) · [Motion, Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/motion.md) · [Reduced Motion criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria) · [Screens 5 gestures](https://help.edovia.com/en/screens-5/features/cursor-control-modes-and-other-gestures) · [iOS keyboard and viewport reports](https://developer.apple.com/forums/thread/800125)
