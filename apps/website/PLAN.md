# MacRemote website: design and implementation plan

## 1. What I looked at first

| Site | What it does well | What MacRemote should not copy |
| --- | --- | --- |
| **Raycast** (raycast.com) | The product UI is the hero: an accurate macOS menu bar and launcher, shown big. Short headlines. | Near-black ground with a red glow. Almost every dev-tool site looks like this now. |
| **Screens by Edovia** (edovia.com/screens) | Closest competitor. "Your computers. Anywhere." with devices placed on a world map. Shows every platform. | Purple glows and a stock map. "Anywhere" is drawn literally, not shown working. |
| **Tailscale** (tailscale.com) | Explains networking trust in plain words. Calm and light, with diagrams that are about the real mechanism. | Proof rows of customer logos and big statistics. MacRemote has neither, and must not invent them. |
| **Linear** (linear.app) | Typographic restraint, careful greys, a workflow drawn as columns joined by arrows. | The muted grey-on-black monotone. |
| **Jump Desktop** (jumpdesktop.com) | Clear offer: "Remote Desktop That Feels Local". | Pastel blobs and a generic serif hero, which is the generic SaaS default. |

The category's habit is a dark gradient, a centred headline, a floating device mockup and a grid of feature cards. MacRemote takes the opposite route: **it is a station information system for your Mac.** Every session is a departure, with an origin (where you are), a destination (your Mac), a route (relay, then direct) and a status. This isn't decoration. It is how the app already describes itself: the Mac window says *"Showing Built-in Display · directly on the local network · 1:53"*, and the app keeps an activity log of every connection.

## 2. Sections

| # | Section | Purpose | Content and presentation | CTA |
| --- | --- | --- | --- | --- |
| 0 | **Sign band (nav)** | Wayfinding, plus a download button that is always within reach | Blue enamel band. Icon and wordmark, then How it works · Features · Control · Setup · Developers, then a GitHub star link and a yellow **Download** button. Sticky; it shrinks after you scroll. On mobile it becomes a menu sheet. | Download, GitHub |
| 1 | **Hero: Departures** | Explain the product in seconds and show it working | Headline "Your Mac, from anywhere.", one plain sentence, Download (yellow) and View on GitHub, then the specs line (0.7.0 · macOS 15+ · Apple silicon & Intel · 15 MB · Free). Below, a full-width **split-flap board** whose letters flip to show sessions: TIME / FROM / TO / ROUTE / STATUS. Visitors can type their own city to "depart" from there. | Download, GitHub |
| 2 | **On the phone: interactive demo** | Prove that the iPhone really drives the Mac | A large iPhone in landscape built in HTML, showing the real phone-control screenshot. A pointer moves, taps ripple and keys on the key bar light up in sequence. Beside it, a short list of 5 tabs (Screen / Pointer / Keys / Window / Files) switches what the demo shows. Real portrait screens (pairing, window picker, files) come from the app's own screenshots. | none |
| 3 | **Route: how it works** | Earn trust in the architecture | Fully enamel blue. A transit-map line with three stations, iPhone, Relay and Mac. The relay "introduces" both sides along a dashed line, then a solid yellow direct line draws between phone and Mac as you scroll. Three stops: Pair once · Signed hello · Direct and encrypted. | Read the architecture |
| 4 | **Timetable: features** | Show everything it does without card grids | A white timetable sheet. Rows of a timetable: pictogram, feature name, plain description, and a fact column in tabular figures (H.264 · up to 60 fps, ⌘ ⌥ ⌃ ⇧ F1–F12 …). A keycap rail shows the real key bar. | none |
| 5 | **Control: you decide who boards** | Answer "is this safe?" | The real Mac app screenshot on the charcoal board, with a log of controls next to it: approve each phone, view only or control, a matching pairing code, the key in the Secure Enclave, a banner and ⌃⌥⌘D to end a session, idle timeout, activity log, Face ID lock, shared folders only. | Threat model |
| 6 | **Setup: three stops** | Remove fear of installing | An itinerary on one line: Mac (download, drag to Applications, Open Anyway, setup assistant) → iPhone (Safari, Add to Home Screen, scan) → Approve (Allow Control or View Only). The DMG window screenshot and the setup steps strip. | Download, Setup guide |
| 7 | **Developers: run your own relay** | Win over tinkerers | A terminal block with the real Wrangler and build commands, the stack as station signs (ScreenCaptureKit, VideoToolbox H.264, WebRTC, Cloudflare Workers, Secure Enclave P-256), and links to the docs. | GitHub, Docs |
| 8 | **Questions** | Clear the last doubts | Six questions in a timetable style, using native `<details>` elements: cost, App Store, what the relay sees, mobile data, requirements, the "can't be checked" warning. | none |
| 9 | **Now boarding (final CTA)** | Close the page | A one-row split-flap board: MACREMOTE 0.7.0 → YOUR MAC · NOW BOARDING. A big yellow Download, GitHub, What's new in 0.7.0, the SHA-256 note and all releases. | Download, GitHub |
| 10 | **Footer** | Housekeeping | Enamel band: links, docs, version, "Mac and iPhone are trademarks of Apple Inc." | none |

## 3. Typography

- **Overpass** (variable, 300–900), the open-source descendant of *Highway Gothic*, the typeface of road and wayfinding signs. It is the right voice for a page built on signage. Display at 800 with tight tracking (-0.035em). Body at 400, 1.06–1.125rem, line height 1.55, max 68ch.
- **Overpass Mono** (400–700) is used only for real data: flap characters, times, versions, commands and the timetable's fact column. Figures are tabular.
- Scale (fluid, using clamp): Display 3.2→6rem · H2 2.2→3.75rem · H3 1.25→1.5rem · Body 1.0625rem · Small 0.875rem · Flap 0.95→1.6rem.
- Both fonts are self-hosted as woff2 (Latin subset), with `font-display: swap`.

## 4. Colour system

| Role | Token | Value | Use |
| --- | --- | --- | --- |
| Hall (page ground) | `--hall` | `#111214` | Default dark ground |
| Board | `--board` | `#1a1b1e` | Board housings, panels |
| Flap | `--flap-hi` / `--flap-lo` | `#2a2b2f` / `#222327` | The two halves of a flap |
| Seam | `--seam` | `#08090a` | Hinge line, deep shadow |
| Flap ink | `--flap-ink` | `#f1ede3` | Characters (Solari warm white) |
| Enamel | `--enamel` | `#1452c4` | Sign bands, the route section (from the app icon) |
| Enamel deep | `--enamel-deep` | `#0c3a92` | Hover and pressed states on enamel |
| Signal | `--signal` | `#ffcb1f` | Only what is live: connected, the primary CTA, the direct route |
| Paper | `--paper` | `#eef0f3` | Timetable and questions sheets |
| Ink | `--ink` | `#14161a` | Text on paper |
| Text | `--text` / `--muted` | `#f3f4f6` / `#a2a5ad` | Text on dark |
| Rule | `--rule` / `--rule-paper` | `#2c2e33` / `#c8cdd5` | Hairlines |
| Stop | `--stop` | `#ff5a48` | Ending a session, the ⌃⌥⌘D key |

Strategy: **Full palette, used by region.** Charcoal, enamel and paper each own whole sections, and yellow is the only highlight. There are no decorative gradients. The only gradient is the light falling on a flap's two halves, which is a real material effect.

## 5. UI and UX

- One 12-column grid, max width 1240px, gutters from 20px to 40px. Section spacing is 96–160px on desktop and 72px on mobile, with more space above a heading than below it.
- Download is never more than one click away (sticky nav, hero, setup, final CTA). GitHub is the secondary action every time.
- Accessibility: semantic landmarks and a skip link. The board is a real `<table>`, with `aria-live="off"` for the flips and an accessible text version of each row. All text meets AA contrast. Focus rings are 3px yellow on dark and enamel on paper. Everything works by keyboard (tabs use arrow keys). Reduced motion turns the flips into instant changes and stops the demo loop.
- Browser surfaces are themed: text selection is yellow on ink, the caret is yellow, the scrollbar is charcoal, link underlines sit 0.2em below the text, and figures are tabular.
- Responsive: the board drops columns on small screens (TIME/FROM/STATUS, then a stacked layout), the phone demo stacks above its tabs, the route line runs vertically on mobile, and the timetable fact column moves under each row.

## 6. Motion

- **Signature: split-flap flips.** Each character cell flips through a few letters before it lands, using a real two-half rotateX fold of about 70ms per step, staggered across the row. On load, the board flips from blank to the first departures, and that is the page's "loading" moment. It cycles every 6 seconds. Typing a city starts a new departure.
- **Route draw:** the dashed signalling path, then the yellow direct line, drawn with stroke-dashoffset as the section scrolls into view.
- **Demo:** a scripted pointer path, tap ripples, key presses and the top bar fading, as in the real app.
- **Micro-interactions:** buttons press down 1px with a darker plate, and the nav underline slides. Elements already visible by default only fade up gently (an exponential ease-out of 16px), never hidden waiting for JS.
- All of this respects `prefers-reduced-motion`.

## 7. Implementation

- `apps/website/` holds a static `index.html`, `styles.css`, `main.js`, `assets/img` (WebP made from `docs/images`) and `assets/fonts`. No build step, no dependencies, no trackers.
- Download: `https://github.com/yugkhandelwal/macremote/releases/latest/download/MacRemote.dmg`. Repo: `https://github.com/yugkhandelwal/macremote`.
- Deploy to Cloudflare Pages (next to the relay) or GitHub Pages. The folder is self-contained.
