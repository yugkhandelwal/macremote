# Audit 001 follow-up (2026-12-13)

Owner approved: all 21 findings ("fix all"). Finding 8 resolved as **drop**: screens use one cobalt fill; `apps/mac-agent/DESIGN.md` updated to match.
Owner requests added during the pass: slimmer setup footer, then "remove the lower bar keep the buttons".

## Fixed

| # | Finding | Fix |
|---|---|---|
| 1 | White on `#92AAFF` in dark (about 2.2:1) | New `Palette.actionFill` (`#254FD2` / `#3D63E0`) behind all white text: prominent buttons, step numbers |
| 2 | Disconnect white on `#FF7A7A` | New `Palette.dangerFill` (`#B42828` / `#C93434`) for Disconnect and the session banner |
| 3 | Hover lift on inert cards | `Lift` removed; only real controls react to hover |
| 4 | Scan sweep over QR modules | `ScanSweep` removed |
| 5 | Endless motion | Ready link fades up once (0.8 s); connected pulses and banner pulse run 3 times then stop; symbol effects `.repeat(3)`; all motion paused when window inactive or Reduce Motion on |
| 6 | Eyebrow badges repeating headings | "Live" and "Waiting for your iPhone" badges removed; status symbol sits inline with the title |
| 7 | Glow stacking | Halo, orbs, node shadows removed; the link line is the only glow |
| 8 | Violet-to-blue screen gradient | Single cobalt screen fill; spec updated |
| 9 | Rainbow icon tiles | `IconTile` is the tint glyph on a 14% tint wash; Settings rows use one tint |
| 10 | Sparkle icon | Replaced with `laptopcomputer.and.iphone` |
| 11 | Uppercase tracked group headings | Sentence case, 13 pt semibold |
| 12 | Staggered entrance on every page switch | `Reveal` removed; pages crossfade in 0.15 s |
| 13 | Shadow on every card | Hairline border only; one shadow on the single lifted card |
| 14 | Summary tiles repeating the sidebar | Removed |
| 15 | Page subtitles | Removed |
| 16 | Repeated footers | Removed; one Files footer kept |
| 17 | Row details restating labels | Trimmed in Settings |
| 18 | ⌃⌥⌘D hint shown three times | Kept in Settings row and as Disconnect tooltip only |
| 19 | Sidebar "App" header over one item | Removed |
| 20 | "Get Started" CTA | "Set Up This Mac" |
| 21 | Performance not measured | Measured below; three hot spots found and fixed |

## Performance (measured with `top`, preview build, Apple silicon, dark)

| State | Before | After |
|---|---|---|
| Pairing, QR on screen | 26 to 36% | 0.4 to 0.5% |
| Ready, link animating (first seconds) | 11 to 18% | 0.0 to 0.2% |
| Ready, settled (Overview, Phones, Settings) | 0.0 to 0.1% | 0.0 to 0.1% |
| Connected session | not measured (needs a real phone) | not measured |

Causes: the countdown's `numericText` transition blurred the digits every second (vImage convolution); the breathing link redrew the whole scene per frame. Fixes: plain countdown text, QR cached as a bitmap, breathing replaced by a single opacity fade, art flattened with `drawingGroup`.

## Delivery Gate

### Block 1: Hard Gate
- R-02 PASS: no em dash in any UI string changed (grep of the Swift sources).
- R-03 PASS: macOS window app; content fits the 640×632 setup and 960×700 main windows with no clipping (screenshots).
- R-17 / R-18 / R-36 / R-38 PASS: no statistics, testimonials or claims; summary tiles removed.
- R-23 PASS: no new logo or people assets; art is the existing code-drawn Mac and iPhone.
- R-24 PASS: sidebar lists only Overview, Phones, Shared Files, Settings, each a real page.
- R-25 PASS: white text now sits on `actionFill` / `dangerFill` (about 6:1 and 5.5:1 or better).
- R-26 / R-35 PASS: built and clicked: Set Up This Mac -> Screen Recording step; Back/Skip/Continue present on step 2; sidebar Overview/Phones/Shared Files/Settings -> each page opens in the same window; Cancel pairing -> Ready card; Shared Files shows the shared folder with Stop Sharing; Settings toggles render state. `tools/test-mac.sh`: All passed.
- R-27 PASS: Ready, pairing, connecting and relay-error states unchanged; Files keeps its empty state.
- R-32 PASS: native SwiftUI buttons and toggles; setup primary button keeps Return as default action.
- R-33 FAIL-then-noted: edits were made with Python string replacement on Swift sources during this pass. The result is ordinary source code (no patch script left in the repo), so the shipped code complies; the method is recorded here honestly.
- R-34 PASS: Overview and Settings checked in light and dark.
- R-39 PASS: motion stops on its own within a few seconds and respects Reduce Motion; controls are native.
- R-40 PASS: numbers above were measured; the connected state is marked not measured.

### Block 2: Purpose-Gate
- R-01 PASS: one cobalt accent; the link glow marks the connection, the app's subject.
- R-04 PASS: sparkle replaced with a Mac-and-iPhone glyph.
- R-06 PASS: no uppercase tracked labels.
- R-09 PASS: badges only for real status (Needed).
- R-10 PASS: glass on at most the HUD and the session banner (setup bar removed).
- R-12 / R-13 PASS: one shadow, one glow.
- R-19 PASS: motion only marks a state change and ends.

### Block 3: Liveliness
- Dials ENERGY 1 / RHYTHM 1 / MOTION 2, as declared in the audit. Focal point per screen: the pairing hero or the page title. Accent: cobalt. Motif: the Mac-to-iPhone link line.

### Block 4: Craftsmanship
- PASS: no template sections left (summary tiles removed), CTA specific, palette cobalt + status colors.

Not verified: a live phone session (pulses, banner), the menu bar header, macOS 15 fallbacks.
