# Phase 1 status: local video

> Phase 3 replaced the Wi-Fi server described below with the Cloudflare relay and pairing; see `docs/phase-3-status.md`.

Goal: see the Mac's live screen on the phone over home Wi-Fi. View only; no remote input.

## How to run

1. `node services/signaling/lan-server.mjs` (port 8790; set `MACREMOTE_LAN_PORT` for both the server and the app to change it).
2. Run the `MacRemote` scheme in Xcode and click **Start Screen Sharing**. Grant Screen Recording if macOS asks, then reopen the app.
3. Scan the code with the phone's camera, tap **Connect**, then click **Allow** on the Mac.

Closing the window or clicking **Stop Sharing** ends the session.

## Built

- Continuous ScreenCaptureKit capture of the main display, up to 30 fps, sent as H.264 over WebRTC.
- Wi-Fi server with a random link token per run, one viewer at a time, and Mac-only endpoints that reject browsers and other devices.
- The Mac owner must approve each phone. Reloading the page asks again.
- Phone viewer with automatic reconnect; it reports its playback numbers to the server log.

## Measured (12 December 2026, test pattern, desktop browser on the same Mac)

1184 × 768 at 30 fps, no lost or dropped frames, 4–8 ms jitter buffer, 1–2 ms decode, 5–7% Mac CPU. These are not phone or real-screen numbers.

## Measured on the iPhone (12 December 2026, real screen, home Wi-Fi)

The owner confirmed the live Mac screen on the iPhone 13 Pro Max in Safari. Over about two minutes:

| Measure | Result |
| --- | --- |
| Resolution | 1184 × 768 |
| Frame rate | 25–30 fps while the screen changes; 5–15 fps when it is still, because unchanged frames are not re-sent |
| Bitrate | 0.1–5.6 Mbps depending on screen activity (6 Mbps cap) |
| Network round trip | 4–14 ms |
| Phone jitter buffer / decode | 35–64 ms / 5–6 ms per frame |
| Packets lost / frames dropped | 29 / 0 of about 2,400 frames |
| Mac CPU (MacRemote) | 4–5% |

Glass-to-glass latency (Mac screen change to phone pixel) has not been measured; the numbers above cover only the network and phone side.

## Phase 1 exit

**Met:** the live Mac screen is visible on the phone and baseline numbers are recorded. Open follow-ups: glass-to-glass latency, sharper text above 1184 × 768, and Chrome on iPhone.

## Known limits

- Frames are capped at 3,600 macroblocks by the negotiated H.264 level 3.1, so a 1512 × 982 display is sent as 1184 × 768. Raising the level needs a custom encoder factory.
- The page uses plain HTTP, so use it only on a trusted home network. The link token and connection setup are not encrypted; the video is. Phase 3 replaces this with HTTPS and paired devices.
- There is no signing certificate on the development Mac, so macOS may ask for Screen Recording again after a rebuild.
