# Phase 4 status: phone experience

Goal: daily use on the iPhone is comfortable, switching networks recovers, and clipboard behaves within browser limits.

## Built (12 December 2026)

- **Home Screen app:** a web app manifest, icons, and iPhone Home Screen tags, so the page opens full screen. In Safari, the pairing screen suggests adding it to the Home Screen first: on iPhone, a Home Screen app keeps its own storage, apart from Safari.
- **Top bar:** Copy, Paste (control only), Sharp/Fast, and Disconnect (✕). It fades while unused, and a status message appears beneath it.
- **Clipboard, on explicit taps:**
  - **Copy** is one tap: select text on the Mac, tap Copy. The Mac presses ⌘C, waits up to a second for its clipboard to change, and sends the new text. If nothing changes, the phone says nothing was selected rather than copying something older. The phone starts its clipboard write during the tap and fills in the text when it arrives, which Safari needs.
  - **Paste** reads the phone's clipboard (iPhone shows its own Paste prompt), sets the Mac clipboard and presses ⌘V.
  - Text only, up to 32,000 characters, and only for phones allowed to control the Mac. Test mode uses a pretend Mac clipboard.
- **Recovery:**
  - The phone starts over after 4 seconds without a connection, or 3 seconds without a new frame (the Mac sends at least five a second). It also starts over straight away when the phone reports a new network or the app returns to the screen.
  - The Mac accepts the same phone again at once. Disconnect stops reconnecting until Connect is tapped. If the Mac's owner ends the session, the phone doesn't reconnect by itself.
- **Updates reach open pages:** iPhone resumes a Home Screen app or Safari tab without reloading it, so the first Phase 4 test still showed the Phase 3 page. The Worker now answers `/version` with its deployed version. The page checks it when it returns to the screen, and every 5 minutes while not connected, and reloads itself when a new version is live.
- **Pinch to zoom** in control mode, up to 4×, magnifying the picture on the phone only. Two-finger drag still scrolls; **1×** resets.
- **Fn** shows F1–F12 in the key bar. The stats line now starts with the session's duration.

## Verified locally

In test mode, with the browser pane as the phone at iPhone sizes:

- One-tap Copy pressed ⌘C on the test Mac and put the text on the phone in about 250 ms. It wasn't run against the real Mac clipboard, to avoid overwriting the owner's clipboard. Paste set the Mac clipboard and pressed ⌘V.
- Pinch zoomed to 4× and sent nothing to the Mac; 1× reset it. Fn showed and hid 12 keys.
- Disconnect, then Connect, worked.
- When the Mac quit mid-session, the phone noticed in about 4 seconds (it had kept showing the last frame for over 6 seconds before this change). When the Mac returned, video resumed 2.8 seconds after relaunch, including app startup.

## Verified on the iPhone (12 December 2026)

The owner confirmed that the Phase 4 features work on the iPhone 13 Pro Max, including one-tap Copy from a selection on the Mac.

## Phase 4 exit: passed (12 December 2026)

- **Daily use:** the owner confirmed it is comfortable on the iPhone: Home Screen app, gestures, keys, zoom, Copy and Paste.
- **Network switch:** turning Wi-Fi off mid-session recovered on mobile data in about 10 seconds (owner's estimate). That includes the phone noticing the drop (3–4 s), finding a new route over mobile data, and the signed reconnect.
- **Clipboard:** works within Safari's limits. Paste shows iPhone's own Paste prompt and works. Copy needs a tap, because a web page can't write to the phone's clipboard by itself.

Possible later improvement: an ICE restart on the existing connection might shorten the network switch, instead of starting a new session.
