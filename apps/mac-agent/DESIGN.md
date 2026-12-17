# MacRemote for Mac: Design Specification

MacRemote on the Mac should feel like a well-made base station. It sits quietly in the menu bar, tells you at a glance whether your iPhone can reach this Mac, and makes every session visible and easy to end. The visual direction is softly lit hardware illustrations, quiet matte surfaces, and restrained Liquid Glass for the floating controls that sit over other content.

This spec covers the native Mac app in `apps/mac-agent`. In MacRemote the **Mac is the host and the iPhone is the controller**: the trackpad, keyboard, media keys and live picture live in the iPhone Home Screen app (`apps/phone-web`), not here. The Mac app's job is to be reachable, to pair and approve phones, to share files deliberately, and to keep the person sitting at the Mac in control. It targets macOS 15 or later and uses platform-native components as its baseline.

## 1. App structure

| Surface | Primary job | How users get there |
| --- | --- | --- |
| Setup assistant | Explain the app, grant Screen Recording and Accessibility, set the relay, pair the first iPhone | First launch, **Overview › Set Up MacRemote…**, Settings › About |
| Main window › Overview | Show whether this Mac is reachable, run pairing, show and end the live session | Dock icon, menu bar **Open MacRemote** |
| Main window › Phones | See, identify and remove paired iPhones | Sidebar |
| Main window › Shared Files | Choose what folders phones with control can use | Sidebar |
| Main window › Settings | Startup, connection, permissions, privacy, about | Sidebar, menu bar **Settings…**, or ⌘, |
| Menu bar | Check status, toggle remote access, pair, disconnect | Status item |
| Session banner | Tell anyone at the Mac that a phone is connected, and end it | Appears automatically during a session; ⌃⌥⌘D ends it |
| Pairing approval | Confirm the matching code, choose Allow Control or View Only | Sheet on the main or setup window when a phone scans the code |

**Settings lives inside the main window.** It is a sidebar destination, not a separate window. ⌘, and the menu bar **Settings…** bring the main window forward and select Settings. This keeps one window to find, one place for status, and the remote access switch always in view.

Keep this Mac's reachability visible on every page: the sidebar footer always shows the remote access switch and its status. Use the same phone illustration, names and status words across Overview, Phones, the menu bar and the banner.

## 2. Visual foundations

### Color

The palette is cool graphite, porcelain and cobalt, with a small periwinkle accent in illustrations. Native controls use system colors; the values below are for app-owned surfaces and art. They are defined once in `Theme.swift` as dynamic colors.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `canvas` | `#F5F6F9` | `#101218` | Detail pane background |
| `surface` | `#FFFFFF` | `#191D27` | Cards, settings groups |
| `inset` | `#EDF0F6` | `#232938` | Artwork wells, QR surround |
| `ink` | `#151924` | `#F2F4F8` | Titles, names |
| `inkSecondary` | `#4F5B70` | `#ABB6CA` | Descriptions, metadata |
| `divider` | `#DBE0EA` | `#333B4E` | Card borders, row separators |
| `action` | `#254FD2` | `#92AAFF` | Primary action, focus, selection |
| `artAccent` | `#7264D9` | `#AEA1FF` | Light accents inside illustrations only |

Status always pairs a symbol with a word:

| State | Symbol | Word | Color |
| --- | --- | --- | --- |
| Ready | `checkmark.circle.fill` | **Ready** | system green |
| Connecting to the relay | spinner | **Connecting…** | secondary |
| Phone connected | `iphone.radiowaves.left.and.right` | **Connected** | action |
| Remote access off | `power` | **Off** | secondary |
| Needs attention | `exclamationmark.triangle.fill` | **Needs attention** | system orange |
| Can't start | `exclamationmark.octagon.fill` | **Can't start** | system red |

Keep the action accent separate from success green, so a prominent button never reads as "connected".

### Type, spacing and icons

- System font throughout. 26 pt bold page titles, 15–17 pt semibold section and card titles, 13 pt body and controls, 11–12 pt metadata.
- 4 pt grid; spacing steps 8, 12, 16, 24, 32. 28 pt page margins in the detail pane. 14 pt card radius, 10 pt for insets. Native buttons, switches and focus rings.
- SF Symbols for actions; original illustrations for device identity. Icon-only controls get a tooltip and an accessibility label.
- Monospaced digits for pairing codes, countdowns and session timers.
- Sentence case, direct verbs: **Pair a Phone…**, **Turn On**, **Disconnect**, **Stop Sharing**, **Open System Settings**.

## 3. Artwork system

Original, simplified hardware portraits drawn in SwiftUI (no bitmap assets): matte shells, soft shadow, a cobalt screen glow, light from the upper left. The Mac is a laptop with a visible hinge and slim base; the iPhone is a rounded slab with a dynamic island. Each renders in three moods: **lit** (ready or connected), **muted** (off or disconnected) and **link** (the curved line between them).

| Asset | Placement | Composition |
| --- | --- | --- |
| Pairing hero | Overview status card, setup Welcome | Mac and iPhone facing each other with one curved link line, the only glow in the app. Dashed when off. Lit when ready, breathing for a few seconds and then holding. Three pulses travel along it when a session starts, then it holds |
| Phone portrait | Phone cards | One centered iPhone in a matte inset; muted when not connected |
| Empty phones scene | Phones with nothing paired | One muted iPhone portrait above **Pair your first iPhone** |
| Menu bar glyph | Status item | SF Symbols: `laptopcomputer.and.iphone`, `laptopcomputer.slash`, `iphone.radiowaves.left.and.right` |

Keep text out of art. Art is decorative and hidden from VoiceOver; the labels beside it carry meaning. Animation in the art respects Reduce Motion (static when on).

## 4. Setup assistant

A fixed sequence with a labeled progress bar (**Step 2 of 6: Screen Recording**). Each step checks its own state live.

| Step | Content |
| --- | --- |
| Welcome | Pairing hero, **Use this Mac from your iPhone**, three plain promises (only approved phones, direct encrypted link, only chosen folders), **Get Started** |
| Screen Recording | Why, live status, **Allow Screen Recording…**, **Reopen MacRemote** fallback |
| Control | Accessibility status, **Open Accessibility Settings…**, **Test Control** with what to expect |
| Relay | Monospaced address field, **Check Address**, inline result |
| Your iPhone | How to add the Home Screen app, QR on a solid white surface, 5-minute expiry |
| Ready | Open at login, keep awake, **Start Using MacRemote** |

The primary button stays bottom-right on every step. **Skip** is available for optional steps. Closing setup before finishing quits, because nothing can run yet.

## 5. Main window

A native `NavigationSplitView`: a 200–230 pt sidebar and a detail pane on the `canvas` color. Minimum window 820 × 600.

**Sidebar**

- **This Mac**: Overview, Phones (count badge), Shared Files (warning badge when the whole Mac is shared)
- **App**: Settings
- **Footer** (always visible): status dot and word, and the **Remote access** switch

**Overview**

1. **Status card**: pairing hero on the left in an inset well, state title and one-line detail, the primary action (**Turn On**, **Pair a Phone…**, **Disconnect**, **Set Up MacRemote…**). During a session it names the phone, says controlling or viewing, shows what's being shown, the route and a running timer.
2. **Pairing card** replaces the status card while pairing: QR code on white, three numbered steps, monospaced countdown, **Cancel**.
3. **Needs attention card** when a permission is missing, with one row per permission and its fix.
4. **Summary tiles**: Phones, Shared Files, Permissions. Each is a button that opens its page.

**Phones**

An adaptive grid of cards (240–300 pt): portrait in an inset well, name, **Connected** or **Paired** status, **Can control and use files** or **View only**, paired date, and a consistent ••• menu slot with **Remove…**. Removing confirms with the phone's name and the consequence (must pair again). Empty state: muted portrait, **Pair your first iPhone**, one **Pair a Phone…** button.

**Shared Files**

A whole-Mac warning banner when that's on. One card listing folders (icon, name, abbreviated path, ••• with **Show in Finder** and **Stop Sharing**). Header button **Share…** menu: **Share a Folder…**, **Share Whole Mac…** (critical confirmation). Footer: only phones allowed to control can use files.

## 6. Settings (in the main window)

One scrolling page of labeled groups. Each row: label, optional one-line explanation, trailing native control. Reversible preferences save immediately.

| Group | Rows |
| --- | --- |
| General | Open at login (switch; note when not in Applications), Turn on remote access when MacRemote opens, Keep running in the menu bar, Keep this Mac awake |
| Connection | Relay address (monospaced field), **Check and Use** with inline result; footer explains changing it reconnects |
| Permissions | Screen Recording and Accessibility rows with status and fix or **Test** |
| Privacy | End a session after (picker), Activity log **Open**; footer says what the log never records |
| About | Setup assistant **Open…**, Version with **Check for Updates** (then **Update**, then **Reopen MacRemote**), Check for updates every day |

### Toggle inventory

| Toggle | Default | When on | When off |
| --- | --- | --- | --- |
| Open MacRemote when you log in | Off | Registers the app as a login item | Unregisters. If macOS needs approval, opens Login Items |
| Turn on remote access when MacRemote opens | On | Connects to the relay at launch | Stays off until turned on |
| Keep running in the menu bar | On | Closing the window leaves the status item | Closing the window quits |
| Keep this Mac awake | On | Holds a sleep assertion while remote access is on | The Mac sleeps on its usual schedule |
| Check for updates every day | Off | Asks GitHub for the latest version number once a day | Checks only when clicked |
| Remote access (sidebar, menu bar) | On after setup | The Mac is reachable by paired phones | Not reachable; paired phones stay paired |

## 7. Menu bar and session banner

Menu: status line, session line and **Disconnect [phone]** when connected, **Watching the screen for [phone]** and **Stop Watching** while a phone waits for a change, whole-Mac warning when shared, **Remote Access** (checkmark), **Pair a Phone…**, **Open MacRemote**, **Settings…** (opens Settings in the main window), **Activity Log**, **Quit MacRemote**.

Session banner: a floating capsule at the top of the screen, excluded from the picture sent to the phone: red dot, **[Phone] is controlling this Mac**, **Disconnect** (⌃⌥⌘D). On macOS 26 it uses regular Liquid Glass; earlier systems use `.regularMaterial`.

## 8. Sheets and alerts

| Surface | Treatment | Actions |
| --- | --- | --- |
| Approve a phone | Native alert sheet with the code in large monospaced digits | **Allow Control**, **View Only**, **Don't Pair**. Closes itself when the phone stops waiting |
| Share whole Mac | Critical alert, no art | **Cancel** (default), **Share Whole Mac** (destructive) |
| Share a folder | Native open panel, prompt **Share** | |
| Remove phone | Confirmation dialog naming the phone | **Remove** (destructive), Cancel |

## 9. Errors and recovery

| Case | Where | Copy | Recovery |
| --- | --- | --- | --- |
| No relay | Overview status | **Finish setting up** | **Set Up MacRemote…** |
| Identity can't load | Overview status | **MacRemote can't start** + reason | none in-app; see troubleshooting |
| Relay unreachable | Overview status | **Can't reach your relay** + reason; keeps trying | **Try Now** / **Connection Settings…** |
| Bad relay address | Inline in Connection | **Couldn't reach it: …** / **isn't a MacRemote relay** | Fix and **Check and Use** |
| Permission missing | Overview attention card, Settings | **Lets your phone see this Mac's screen** | **Allow…** / **Open Settings…** / **Test** |
| Accessibility ignored | Same | stale-entry explanation | remove and re-add, **Test Again** |
| Session waiting for access | Status card | **View only until Accessibility works** | Settings › Permissions |

## 10. Liquid Glass placement

| Surface | Treatment |
| --- | --- |
| Toolbar, sidebar | Native; the system applies its material |
| Session banner (floats over any app) | Regular Liquid Glass capsule on macOS 26 (`glassEffect` in a `GlassEffectContainer`), `.regularMaterial` fallback |
| Window HUD (confirmations at the bottom of the detail pane) | Regular Liquid Glass capsule, 2.6 s, announced once to VoiceOver |
| Setup assistant footer | Floating Liquid Glass bar over the scrolling step |
| Cards, artwork wells, QR, settings groups | Solid `surface` / `inset`; never glass |
| Alerts, sheets, menus | Native |

Glass is reserved for controls floating over content the app doesn't own. Respect Reduce Transparency (the material fallback handles it) and Increase Contrast.

## 11. Motion and accessibility

Motion tokens live in `Theme.swift`: **quick** (snappy, 0.18 s) for hover and press, **standard** (smooth, 0.32 s) for pages and cards, **gentle** (0.6 s) for art and atmosphere. The detail pane sits on an ambient canvas that takes on the state's color. Cards lift on hover. Page sections stagger in by 50 ms. Status symbols animate (`symbolEffect`), and timers roll their digits (`numericText`). The hero art tilts toward the pointer. The full rationale and the U1–U5 phases are in `docs/ui-review.md`.

- 150 ms hover and selection, 250 ms page and card transitions. The hero link pulse is slow (2 s) and stops under Reduce Motion.
- Every action has a label; icon-only buttons have tooltips. Status is announced as text, never color alone.
- At least 4.5:1 for text on app surfaces in both appearances.
- Art is hidden from VoiceOver; status cards combine into one readable element.

### Additions in 0.9

- **Recent activity** sits under the Overview's status card: up to six plain sentences from the activity log, newest first, with **Open Log**. Key fragments and fault-finding lines never show here.
- **Not reachable** is a status of its own (amber `wifi.exclamationmark`), used once the relay has failed to answer. The card names the reason and offers **Try Now** and **Connection Settings…**.
- **••• buttons** are 28 pt circles that tint on hover, the same on phone cards and folder rows, and the same actions are on right-click. Destructive actions come last, after a divider.
- **Hover:** cards lift 1 pt, rows tint. Reduce Motion keeps the tint and shadow only.
- **Session banner** arrives wide, shrinks after 5 seconds to a live dot and the phone's name, and opens again under the pointer.
- **Phone app:** every layer over the picture is a sheet from `sheet.js`: it rises from the bottom, follows a finger dragged down, and closes with Esc. Icons, the keys' symbols included, come from one 24-unit, 1.8-stroke set in `index.html`. During a short drop the last picture stays, dimmed, under "Reconnecting…"; the connect screen returns after 12 seconds.
- **Phone control panel:** a phone's control centre for the Mac, dark in both appearances, with the picture moved up above it. Everything sits on one grid of four columns: a true square with four round buttons (Copy, Paste, Listen, Hide Screen) beside two upright sliders of the same height (brightness, volume), one player capsule with Play brought forward, Mute on its own under the volume, eight round page buttons, and a compact Disconnect capsule, red in its words only. Nothing is stretched to fill the width. While muted, Mute fills with cobalt and the volume's fill goes grey. A disc fills with cobalt while its thing is on. What the connected Mac can't do is left out, not greyed out; a level it can't set gets plus and minus in the slider's place. A slider moves as far as the finger does and never jumps to it, has an edge of at least 3:1, and shows its percentage while held.
- **Phone shapes:** round things control the app (the key bar's top row, panel buttons, Back and Close); square-cornered ones are the Mac's keys. Modifiers are a step darker than the other keys. The key bar has no bar of its own: keys lie on the same black as the picture's surround.
- **Phone colour:** cool greys with one accent, a slightly livelier cobalt than the Mac app's. It means on, or the main action. Depth is tone, never an outline (except with Increase Contrast).
- **Phone rows** start with a 36-point picture (app icon, photo, or a symbol on a tile), names line up at 60 points, and the line between rows starts there too. Text outside a card lines up with text inside it.
- **Phone pages** are dark in both appearances, like the panel they come from; only the connect screen follows the phone's appearance. Short pages and those used while watching the picture (Display, Phone View, Settings) are as tall as the panel and can be pulled up; lists are full height. All share one frame: a 72-point header, then the first thing right under it, with headings, notes and hints 16 points in. On a tablet they keep a phone's width, in the middle. Every page has placeholder rows, an empty state and an error with one button.
- **Phone text** follows the phone's text size from 15 to 23 points, with every size a part of `--t`; the key bar's is fixed, like a keyboard's. Errors stay 10 seconds, go away with a tap, and carry **Try Again** where that helps.
- **Open & Run** is an app drawer: four real icons across (more in landscape), recent and open apps first, then A to Z. A dot means the app is open.
- **Progress** sits on the thing it belongs to: a ring on the file, which becomes a tick and then Save. Messages are one dark capsule that changes its text.
- **Phone View** uses the same lists and cards as the rest of the phone app. It never imitates the look of Mac controls.
- **Privacy Curtain** is black, with one symbol, who is using the Mac and how to end it. It appears only once it's known to be out of the phone's picture.
- **Tell Me When** dims everything outside the chosen part of the picture; its panel takes the bottom in portrait and the corner in landscape.

## 12. Acceptance

| Flow | Check |
| --- | --- |
| First run | Setup can be completed or skipped step by step, and lands in the main window |
| Settings | ⌘, and the menu bar open Settings inside the main window; no separate window appears |
| Reachability | Sidebar footer status and switch are visible on every page |
| Session | Phone name, mode and timer visible on Overview, in the menu bar and in the banner; Disconnect works from all three |
| Phones | Empty, one and many phones lay out cleanly; Remove confirms |
| Appearance | Light and dark both use the token values; glass only on the banner |
