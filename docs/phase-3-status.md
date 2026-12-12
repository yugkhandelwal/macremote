# Phase 3 status: internet access and pairing

Goal: a paired phone connects from mobile data without router changes, and an unpaired phone is refused. Design: `docs/adr/0003-cloudflare-relay-and-device-keys.md`.

## Using it

1. In the Mac app, click **Turn On Remote Access**, then **Pair a Phone**.
2. Scan the code with the iPhone camera and approve on the Mac: **View Only** or **Allow Control**.
3. Later, open the same page on the phone from any network; it connects by itself. Add it to the Home Screen so Safari keeps the phone's key (Phase 4 polishes this).

**Remove** in the Mac app unpairs a phone at once. Turning remote access off, or closing the window, disconnects from the relay. The screen is captured only while a paired phone is connected.

## Local development

```sh
npm run dev --prefix services/signaling      # relay and phone page on http://127.0.0.1:8787
MACREMOTE_SERVER=http://127.0.0.1:8787 MACREMOTE_SHARE_TEST=1 open -n ~/Library/Developer/Xcode/DerivedData/MacRemote-*/Build/Products/Debug/MacRemote.app
```

Test mode uses a separate identity and paired-phone list (`MacRemote-Test`), sends a test pattern, approves pairing by itself, and only logs input.

## Verified locally (12 December 2026)

With the relay running in Wrangler and a desktop browser as the phone:

- Pairing, signed session setup, video at 30 fps, and control (logged only).
- Reopening the page reconnects without pairing again.
- Refused: reusing a pairing code, a session from an unpaired key, and an answer signed with the wrong key while using a paired phone's public key.
- The relay rejects a Mac that cannot sign for its room, and phone connections from other websites.

## Verified on the live service (12 December 2026)

Deployed to the owner's Cloudflare account on the Workers free plan.

- **Exit gate met.** The owner paired the iPhone 13 Pro Max by QR code with control allowed, then connected from mobile data with Wi-Fi off, with no router changes. The owner confirmed it works.
- **Unpaired phone denied.** A fresh key asking the live relay for a session got `denied: not-paired` while the Mac was online.
- The live page sends its Content-Security-Policy, and the relay refuses phone connections from other websites.
- The first session after a rebuild failed until Screen Recording was allowed again. This happens because the app is ad hoc signed.

Not yet recorded: the route type (direct or STUN) and the frame rate and bitrate over mobile data. The app was reopened outside the logged session. Record them on the next mobile test from the Mac's `phone …` log lines. TURN is still unneeded.

## Sharper picture (12 December 2026)

The Mac now sends the display's real pixels (3024 × 1964 on this Mac) instead of 1184 × 768, at up to 20 Mbps.

WebRTC negotiates H.264 level 3.1, which caps frame size. `SharpEncoderFactory` encodes at level 5.2 instead, and the receiver reads the level from the stream. The phone page and relay are unchanged.

Measured in test mode, with the browser pane as the phone: 3024 × 1964 at 30 fps, 3.2–3.7 Mbps, 3 ms decode, no lost frames, 9–14% Mac CPU.

The owner confirmed the picture is sharper on the iPhone 13 Pro Max in Safari. Still to check: how it behaves over mobile data. WebRTC lowers the frame rate rather than the resolution when bandwidth is short, so text stays sharp.

## Latency (12 December 2026)

Measured in test mode, with the browser pane as the phone on the same Mac, so network delay is near zero. The Mac's test pattern flips a square whenever input arrives, and the page times a tap until the change appears in a decoded frame. Still screen, median of 15 taps:

| Setting | Tap → decoded frame | Mac encode per frame |
| --- | --- | --- |
| Retina 3024 × 1964, 30 fps | 66 ms | ~28 ms |
| Retina, 60 fps | 61–70 ms | ~27 ms |
| Standard 1512 × 982, 30 fps | 40 ms | 8 ms |
| Standard, 60 fps (**Fast**) | 44 ms | 8 ms |

A constantly moving picture raised the Retina figure to 119 ms. Encoding the large Retina frames is the main cost.

Changes made:
- Capture and send at 60 fps.
- The phone shows a **Sharp / Fast** button. Fast sends a quarter of the pixels and switches live without reconnecting. The choice is remembered on the phone.
- Stats now include the Mac's encode time (`encodeMs`) and the phone's receive-to-decoded time (`processMs`).

Over a real network, add the one-way trip twice (the tap goes over, the picture comes back) and Safari's playback buffer. Phase 1 measured 35–64 ms of buffering on the iPhone over Wi-Fi.

Not done:
- An encoder using VideoToolbox's low-latency mode, which could cut Retina encode time.
- Drawing the pointer on the phone immediately, before the Mac's picture catches up.

## Permissions after rebuilds (12 December 2026)

Each ad hoc signed build looked like a new app to macOS, so it forgot Screen Recording and Accessibility. Without Accessibility the Mac falls back to view-only, and the phone hid its controls.

Changes:
- The app is now signed with **MacRemote Local Signing**, a self-signed certificate in the owner's login keychain (`tools/make-signing-cert.sh`). After a rebuild, the identity macOS checks (`identifier com.yugkhandelwal.MacRemote and certificate leaf = <hash>`) stayed the same.
- If control was allowed but Accessibility is missing, the session starts as view-only. It switches to control within 2 seconds of the permission being granted, without reconnecting.
- The phone shows "View only until you allow MacRemote in Accessibility on your Mac" instead of only hiding the controls.

The first launch of the newly signed build asks for both permissions once more. After that they persist. The owner granted them and confirmed that phone control works with the signed build.

## Left for Phase 4

- Home Screen install (PWA manifest), so Safari keeps the phone's key and the app opens full screen. The phone page can now scan the pairing code itself (**Scan Pairing Code**). This matters because a Home Screen app on iPhone keeps storage apart from Safari, so a code scanned with the Camera app would pair Safari and not the Home Screen app.
- Show the relay address and the connected phone's network route in the Mac window.
