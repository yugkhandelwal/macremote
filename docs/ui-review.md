# MacRemote UI review and plan

A designer's read of the Mac app as of 13 December 2026, judged against desktop apps widely praised for their interface, followed by the phased plan this repo now implements. UI and feel only; features are out of scope.

## 1. The bar: what acclaimed desktop apps do

| App (platform) | What its UI gets right | What MacRemote takes from it |
| --- | --- | --- |
| **Things 3** (Mac) | Calm canvas, generous spacing, one accent, motion that explains (items lift, then settle). Nothing decorates; everything clarifies. | Restraint. One accent, a matte canvas, springs instead of linear fades. |
| **Apple Find My / System Settings** (Mac) | Device identity by illustration, status as symbol + word, sidebar navigation with the page title as the anchor. | Device portraits, symbol + word status, sidebar pages, Settings in-window. |
| **Raycast** (Mac) | Snappy feedback in under 150 ms, keyboard-first, toast HUDs that confirm without interrupting. | A glass HUD that confirms actions ("Stopped sharing Downloads") and then leaves. |
| **CleanShot X** (Mac) | Floating controls over arbitrary content stay legible because they sit on real material, with a clear edge. | The session banner and HUD on Liquid Glass with a hairline edge and safe insets. |
| **Linear** (Mac and Windows) | Status color as a quiet signal, dense information that still breathes, crisp tabular numbers. | Tabular timers with rolling digits, small status capsules, quiet borders. |
| **Arc** (Mac and Windows) | The window feels alive: a soft colored atmosphere that changes with context. | An ambient glow behind the canvas that takes on the state's color: grey off, green ready, cobalt connected. |
| **Windows 11 Settings / Files** (Windows, Fluent) | Mica-style backgrounds, rows with leading icon tiles, and clear grouping for settings. | Icon-tile rows and grouped cards in Settings. Glass belongs to floating layers only, not to rows. |
| **Flighty** (iPhone, cited for its live states) | One hero number, live and animated; the whole screen reorganises around "what's happening now". | During a session the Overview becomes a live panel with a large running timer. |

## 2. Where MacRemote stands (after the first redesign)

**Working**
- Clear structure: Overview, Phones, Shared Files and Settings in one window; the remote access switch is always visible.
- Honest status (symbol + word), a consistent palette in light and dark, and original device art.

**Gaps, compared with the bar above**

| Area | Gap |
| --- | --- |
| Depth | The art is flat. There's no light, floor shadow or parallax, so the hero reads as clip art rather than hardware. |
| Atmosphere | The canvas is a flat fill in every state. The window doesn't feel different when a phone is connected. |
| Motion | Pages swap instantly. Status changes fade at best. Symbols never animate, and the timer digits jump. |
| Feedback | Actions such as Stop Sharing or Remove happen silently. `model.status` messages are never shown. |
| Live state | A connected session is one line of small text. It isn't the moment the screen is built around. |
| Liquid Glass | Used only on the banner, and nothing in the window shows what glass is for (layers floating over content). |
| Setup | Still the old plain layout: text plus buttons, with no art per step and a plain progress bar. |
| Menu bar | Plain text items. Status is not glanceable at the top of the menu. |
| Hover and press | The cards are static. Nothing lifts or responds to the pointer. |

## 3. Plan: UI phases

These phases extend the roadmap in `project-plan.md` (phases 0–6 are built). Each one is shippable on its own.

### U1. Foundations: motion, depth, atmosphere, tint
- Motion tokens: `quick` (snappy 0.18 s) for hover and press, `standard` (smooth 0.32 s) for cards and pages, and `gentle` (0.6 s) for art. Each has a short fade fallback under Reduce Motion.
- The app tint is the cobalt action color, so native switches, prominent buttons and selection all match.
- **Ambient canvas:** two soft radial glows at the top of the detail pane, tinted by reachability and cross-fading over 0.6 s when the state changes. They give the window an atmosphere and give glass layers something to refract.
- **Lift:** a hover and press modifier for cards and tiles (1 pt rise, deeper shadow, stronger border). Layout never shifts.
- Pages enter with a fade plus an 8 pt rise; the sections inside stagger by 40 ms.

### U2. 3D art
- Hardware lit from the upper left: a gradient shell, a specular edge highlight, a screen with a diagonal reflection, and a soft floor shadow.
- The laptop gets a keyboard deck drawn in perspective. The phone gets a side rail and a camera dot.
- **Parallax:** the hero tilts up to 6° toward the pointer (`rotation3DEffect`) and settles back on exit. Static under Reduce Motion.
- **Live link:** the curved line is dashed when off. When ready it glows and "breathes" slowly. During a session, three light pulses travel along it from the phone to the Mac.
- A halo glow behind the screens, in the state color.

### U3. Live states and feedback
- **Session panel:** while a phone is connected, Overview shows the phone's name, a large running timer with rolling digits, chips for Controlling or Viewing, what's shown and the route, and **Disconnect**.
- **Animated symbols:** the radio waves move during a session, Connecting pulses, and Ready bounces once on arrival (`symbolEffect`).
- **Glass HUD:** each `model.status` message appears as a Liquid Glass capsule at the bottom of the window for 2.6 s. It never covers controls, and VoiceOver announces it once.
- **Sidebar:** a live dot on Overview during a session, and a warning dot on Shared Files when the whole Mac is shared.

### U4. Liquid Glass, used where it means something
- The window HUD, the session banner and the setup footer bar float over content, so they use regular glass (`glassEffect`). The banner's dot, text and Disconnect button sit in one `GlassEffectContainer`.
- Cards, rows, the QR surface and art stay solid, as the spec requires. Before macOS 26, glass falls back to `.regularMaterial`.

### U5. Setup, banner and menu bar
- **Setup:** an ambient canvas and a large glowing icon tile per step with an animated symbol. Step dots replace the progress bar. Steps change with a horizontal spring slide, and the footer is a glass bar.
- **Banner:** a glass capsule with a pulsing red dot, the phone's name in semibold, and a hint for the ⌃⌥⌘D shortcut.
- **Menu bar:** a status header view at the top of the menu, with the same glyph, the state word in its color, and the phone name during a session.

### Later (not in this pass)
- Restyle the phone Home Screen app (`apps/phone-web`) to the same tokens and glass language. It's separate work in HTML and CSS, with its own testing on a real iPhone.
- Commissioned raster art for the DMG background and website hero, to match the in-app SwiftUI art.

## 4. Acceptance

- Every animation has a Reduce Motion path. No art animates while the window is hidden or in the background.
- Text on app surfaces meets 4.5:1 in light and dark. Glass layers carry a hairline edge and stay readable over light, dark and busy content.
- Status is never shown by color alone.
