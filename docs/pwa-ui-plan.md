# Phone app: interface and motion plan

17 December 2026, for 0.9.1. Phases 1 to 3 are built on the `pwa-motion` branch, live on the relay and in Mac app 0.9.2 (not a public release yet). Phases 4 and 5, and the refinement after them, are on the same branch and live on the relay since 17 December 2026; what needs a real iPhone is still to do. Every feature stays; some move to a better place.

## How it was checked

Every page was opened in a phone-sized browser against a test Mac, in light mode, plus the main screen and menu in landscape. Opening and closing was timed at full speed and with the processor slowed four times. The styles and scripts were read in full or searched for every animation.

**Limits:** a desktop browser isn't an iPhone. Graphics cost, heat and touch feel need a real one. Colour contrast wasn't measured. Start-up over a slow network couldn't be measured either, because the saved copy of the page got around the simulated network.

## What's already good (keep)

- Opening the menu and all 8 pages drew every frame on time, even with the slowed processor.
- Every button measured was at least 44 × 44 points.
- One set of colours, light and dark; motion reduced when the phone asks for it; only `transform` and `opacity` move in sheets.

So the app isn't slow at drawing. It feels less than premium because of **how it's arranged and how it answers the finger**.

## What's holding it back

| # | Found | Why it matters |
| --- | --- | --- |
| 1 | The key bar always takes three rows, about 22% of the portrait screen, and is bright white beside a dark picture | The Mac is the content, and it gets the smallest share |
| 2 | The menu is 8 tiles, 2 cards and up to 13 rows, taller than the screen. Lock and Disconnect are below the fold | Everyday and once-a-month things look equally important |
| 3 | Every page covers the whole picture | You can't see the Mac react while you use it |
| 4 | Going menu → page → back is two sheets passing each other, not one place leading to the next | You lose your sense of where you are |
| 5 | Sheets can be dragged only by their header, and after letting go always take 320 ms whatever the speed of the finger | A flick feels ignored |
| 6 | A three-finger swipe shows nothing until the Mac has switched, then a message | It feels late even when it's fast |
| 7 | Volume and brightness are single steps with no level shown | Many taps, no feedback on the phone |
| 8 | Windows are listed in two places: Screen & Picture and Desktops & Windows | Two answers to one question |
| 9 | Small inconsistencies: "Done" is blue on most pages and grey on one; text shifts 4–5 points between rows with app icons and line icons; only Files shows placeholder rows, others say "Asking your Mac…" | The eye reads these as unfinished |
| 10 | `navigator.vibrate` is used in three places. Safari on iPhone doesn't have it | iPhone users feel nothing |
| 11 | The page starts with 23 separate files, found one after another | Avoidable waiting on mobile data at first open |

## Design direction

**The Mac is the screen; everything else is a thin, dark layer that gets out of the way.** Same cobalt and graphite as now. Premium here means calm, exact and immediate, not more decoration.

What research says, and what it means here:

- Screens 5 offers several toolbar styles and a compact movable one → make the key bar collapsible, not a fixed block.
- Apple warns that too much glass distracts from content, and WebKit says background blur needs extra drawing passes → no blur over live video. Use a solid dark tint.
- Good sheets finish with a spring that starts at the finger's speed and can be caught halfway → build that into `sheet.js`.
- Safari's notes list hardware acceleration for `linear()` springs only in the 27.3 beta → use ordinary curves for taps, and a small spring script only when a finger lets go.
- Since iOS 26.5, pages can reportedly only give a haptic tick when a finger really taps a native switch → use native switches; let sight carry the rest.

## Visual style

Try it: [pwa-ui-preview.html](pwa-ui-preview.html) shows the main screen, the control panel, one page and the motion. It's a sketch with made-up content, not the app.

- **Two surfaces.** Anything over the live picture (key bar, control panel, messages) is dark graphite in both appearances, so the Mac stays the brightest thing. Full-height pages follow the phone's light or dark setting.
- **Depth by tone, not lines.** Three steps (stage, layer, raised) replace the outline around every card. Shadows only under things that float.
- **Colour means something.** Cobalt: on, or the one main action. Red: leaving or deleting. Everything else is neutral.
- **Type:** five styles instead of today's eight sizes: 22 bold (titles), 17 semibold and 17 regular (rows), 15 (buttons, details), 13 (labels). Numbers keep equal widths.
- **Shape:** 12 for keys, 18 for tiles, 26 for sheets. Inner corners are always smaller than the outer ones.
- **Space:** steps of 4; 16 at the sides, 10 between tiles, 24 between groups.
- **Icons:** one set, 24 points, 1.7 line. Apps always show their real icon.

## Components

| Component | Today | New |
| --- | --- | --- |
| Key | Light grey block | Graphite, tints at touch-down; a modifier that's on is cobalt, a locked one has a bar |
| Sheet | Full height, header drag, fixed close | Half and full height, drag anywhere, spring, can be caught |
| Page header | Back, title and a varying Done button | Back and title only; the sheet itself closes everything |
| Tile | Outlined, steps only | Filled; one kind for actions, one that stays lit when on |
| Slider | None | Thick filled bar you drag anywhere on |
| Segmented control | Highlight jumps | Highlight slides under the choice |
| Switch | Drawn by us | Native switch, for the tick and VoiceOver |
| Row | Text shifts with the icon | Fixed 36-point icon column, two lines at most, one thing at the end |
| App grid | A list | Four across, real icons, a dot under open apps |
| Desktop card | Small map | Same, and grows into the picture when chosen |
| Search | Only on long lists, scrolls away | Stays under the title |
| Waiting | Text on most pages | Placeholder rows in the final layout, only after 150 ms |
| Progress | A thin bar in its own list | A ring on the file or button it belongs to |
| Message | New one each time | One capsule whose width and text change |
| Empty and error | A sentence | What happened, and one button that helps |

## Motion rules

| Moment | Motion | Time |
| --- | --- | --- |
| Press | Scale to 0.97 and tint, at touch-down | Next frame, back in 160 ms |
| Finger moving something | Follows exactly, no delay | Every frame |
| Finger lets go | Spring from the finger's own speed, no bounce; can be caught | About 250–350 ms |
| Open by tap | Rises from where it was tapped | 280 ms |
| Close | Quicker than opening | 200 ms |
| Page inside a sheet | Slides from the right; the old one moves a third as far | 280 ms |
| Content arriving | Cross-fade from placeholder rows of the same height | 150 ms |
| Keys and repeated actions | No animation beyond the press | – |

The moments worth designing, one per place:

1. **Connecting:** the drawn Mac's screen grows into the real picture.
2. **Changing desktop:** the picture follows the fingers, and the dot for the current one stretches.
3. **Opening the control panel:** it rises while the picture slides up and dims in step with it, so the Mac stays in view.
4. **Choosing a desktop or window:** its card grows into the picture.
5. **Keys:** the bar opens upwards and its arrow turns.
6. **Downloading:** the ring closes and becomes a tick.
7. **Reconnecting:** the picture dims and comes back in colour.

Nothing loops while the picture is live. With Reduce Motion, movement becomes a short fade.

## The work

### Phase 1. Foundation: how everything moves
- `sheet.js`: drag from anywhere on the sheet when its content is at the top, spring release, catch it mid-way, and **half and full heights**.
- One sheet with pages inside: menu → page → back slides sideways. Swipe from the left edge goes back.
- One set of parts used everywhere: header, row with a fixed icon column, switch, segmented control, slider, placeholder row, empty and error states.
- Fixes findings 4, 5, 9, 10. *Done when a flick closes faster than a slow drag, a closing sheet can be caught, and no page has its own header or row style.*

**Built.** Moved to phase 3, where they're first needed: half-height sheets, sliders, and native switches.

### Phase 2. The main screen
- **Key bar in dark graphite, one row by default:** •••, Type, pointer mode, desktops, ⌘, and a button that expands to all keys. Swipe it up to expand, down to shrink; it remembers. Every key stays.
- While typing, the modifiers and arrows sit directly above the phone keyboard.
- Desktop swipes: the picture leans with the fingers at once, with dots for where you are, and settles when the Mac has switched.
- Connecting → picture: the drawn Mac screen grows into the real picture.
- Landscape: the same short rail, with no scrolling needed for the main keys.
- Fixes 1, 6. *Done when the resting key bar takes 10% or less of the portrait screen.*

**Built.** The resting key bar is 58 of 844 points (7%) in a browser, where it was about 22%. The picture leans with the fingers and springs back on release; the Mac's own slide to the next desktop then shows in the picture.

### Phase 3. A control panel instead of a long menu
- Half height, so the Mac stays visible above it.
- Top: connection, Copy, Paste. Middle: **volume and brightness sliders** that show the Mac's real level, and media buttons. Below: a 3-across grid of the six features. Then Sound and Curtain as toggles.
- Key bar, Face ID and Switch Mac go into **Settings**. Lock and Disconnect are always visible at the bottom.
- The sliders need a small addition to the Mac app. Older Macs keep the step buttons, and displays that don't report brightness do too.
- Fixes 2, 3, 7. *Done when everything used daily is reachable without scrolling on a 390 × 844 screen.*

**Built.** The panel is 508 of 844 points and nothing in it needs scrolling at 390 × 844. Settings has the phone's own switches. The sliders need the next Mac app; older ones show step buttons.

### Phase 4. Each page
- **Desktops & Windows:** takes over the window list. Choosing a map makes it grow into the picture. Each window offers "Go to" and "Show only this".
- **Screen & Picture** becomes **Picture:** display and quality, half height.
- **Open & Run:** search at the top, a grid of app icons, recent ones first.
- **Files:** larger previews for photos, progress as a ring on the file itself, swipe a row to download.
- **Phone View:** half height beside the live picture; a pressed row shows its progress in place.
- **Tell Me When:** snaps to a window's edges; a small bell on the main screen while watching.
- **Messages:** one small capsule that changes its text instead of reappearing, and never covers a title.
- Fixes 3, 8. *Done when every page has loading, empty, error and done states.*

**Built.** Differences from the plan:

- **Open & Run is an app drawer:** recent and open apps first, then every app from A to Z in a grid, with a dot under open ones. Apps and Shortcuts are two tabs, and one search covers both. With 28 apps or more, a strip of letters at the side jumps through the list.
- **Windows:** tapping a window goes to it, and **Only This** shows it alone.
- **Files:** a file's ring becomes a tick, then Save. Uploads, and downloads from a folder that isn't open, show at the top.
- Picture still lists windows for Macs older than 0.9.1, which have no Desktops & Windows page.

### Phase 5. Speed and proof
- Load all scripts at once (`modulepreload`), and load Files, Phone View, Open & Run and Tell Me When when first needed.
- Measure before and after: first paint and time to picture on throttled 4G without the saved copy, and frames during every motion.
- Check contrast, VoiceOver, larger text, Reduce Motion, 320 to 430 point widths and landscape.
- On a real iPhone: a 10-minute session for heat and battery, and the feel of every gesture.
- Fixes 11. *Done when no motion drops more than one frame on a real iPhone and time to picture is no worse than now.*

**Built; the real iPhone part is still to do.** The four pages, with their styles in `pages.css`, load 1.5 seconds after the picture appears, or at the first tap.

Measured in a desktop browser on simulated 4G with the processor slowed four times, without the saved copy, against a relay on the same Mac (medians):

| | Before | After |
| --- | --- | --- |
| Loaded before the picture | 102 KB | 88 KB |
| First paint | 628–644 ms | 644 ms |
| Time to picture | 1914–2015 ms | 1927 ms |

So there is less to load, but no real gain in time.

- **Frames:** one late frame (33 ms), the first time the panel opens; none after that, with the processor slowed four times.
- **Layout and contrast:** nothing overflows or is cut off, no button is under 44 points and no text is under 4.5:1, on seven pages in light mode at 320, 360, 390 and 430 wide and two landscape sizes, and in dark mode at 390.
- **Reduce Motion:** nothing moves. **VoiceOver:** every control has a name in the browser's accessibility tree; VoiceOver itself wasn't run.
- **iPhone simulator, Safari:** the drawer, its letters and search, swipe to download, and half to full height work.

**Needs a real iPhone:** 10 minutes of use for heat and battery, the feel of every gesture, and frames during motion.

### Refinement after phase 5

The panel became a control centre on a four-column grid, with upright sliders and round buttons; Settings and Lock joined the pages, and Disconnect has its own place. The key bar lies on the picture's black, with drawn symbols. New greys, no outlines, one picture column in every list, and the panel's parts come forward one after another when it opens.

Measured as in phase 5: no late frames, time to picture 1945 ms (was 1927), first paint 680 ms (was 644), 89 KB before the picture (was 88). The panel is 524 of 844 points.

After trying it on a real iPhone: the panel's shapes were too wide, and a strip of the page stayed empty at the bottom. iOS gives a Home Screen app a page shorter than the screen by the status bar (812 of 874 points) unless the document is as tall as the screen, so it now is. Check layout as a Home Screen app, not only in Safari, where this doesn't show. The panel is now 559 of 844 points.

### Weaknesses fixed after a review against common standards

- **Start:** the saved copy opens first and is renewed behind it, whole and by version. First paint is 40–48 ms at any network delay; it was 648 ms at 300 ms and 4 s on a dead network. A new version takes over at once on the connect screen or on coming back to the app, otherwise at the next start.
- **Text** follows the phone's text size, from 15 to 23 points. Nothing is cut off at the largest from 320 points wide.
- **Pages** share one frame, one look and one set of insets. Full pages no longer turn light in light mode: they come from the dark panel and go back to it.
- **Also:** slider edges and percentages, Try Again on errors, three steps before the first pairing, exact status words, Trackpad or Touch remembered, gestures in Settings, clearer names (Listen, Hide Screen, Display), and a phone-sized panel on tablets.

iPhones don't let web pages vibrate, so sliders nudge at their ends instead.

## Risks

- A shorter key bar hides keys people are used to. It opens expanded for existing users, with one hint.
- Sideways swipes could clash with Safari's own back gesture. In Safari, the app leaves the screen's edge alone; the Home Screen app uses it.
- Phases 1 and 2 touch the code that sends input. Existing input tests must pass unchanged.

No framework is added: the app stays plain HTML, CSS and JavaScript.
