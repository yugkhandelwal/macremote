# Phase 0 status

## Completed locally

- One Git repository and buildable Xcode Mac app under `apps/mac-agent`.
- Local phone web scaffold and localhost signaling hello protocol, with automated Node tests.
- Initial architecture, threat model, cost, test matrix, and ADR documentation.
- CI workflow: Linux tests on push/PR and manual macOS build.
- Private GitHub repository `yugkhandelwal/macremote`; first foundation workflow passed.
- Fresh GitHub clone built the Xcode app and passed both Node test suites. The latest GitHub foundation workflow passed.
- The shared Xcode project was opened and the MacRemote status window launched successfully on this Mac.
- ScreenCaptureKit captured one 1512 × 982 frame. Accessibility permission was granted, and the explicit one-pixel CGEvent probe reported success.
- GitHub main branch rules prevent deletion and force pushes; dependency alerts and automated security fixes were enabled.
- Pinned `stasel/WebRTC` 159.0.0 resolves and builds in both the isolated spike and the Xcode app.
- The Xcode app's synthetic H.264 check encoded one 640 × 360 frame of 763 bytes. Restricted command runs could not create a VideoToolbox session (`-12903` and `-12908`).
- A synthetic WebRTC sender in the Xcode app connected to iPhone Safari over local Wi-Fi. In a 30-second run it encoded 417 frames with VideoToolbox and sent 994 packets (905,368 video bytes). In a second run on 12 December 2026 the owner saw the moving pattern on the iPhone; the Mac encoded 221 frames and sent 502 packets in 30 seconds (about 7 fps, below the 15 fps target).

## Still required for Phase 0 exit

- Record the phone's decoded-frame count, latency, and Mac CPU use, and find why the second run reached only about 7 fps. Then test Chrome.
- Encode captured frames with WebRTC, now that the synthetic video path is validated.
- Record the exact iOS/browser versions and Mac display configuration in `docs/test-matrix.md`.
- Confirm the account's GitHub Actions billing cap or usage alert so private-repo workflows remain within the ₹0 budget.

Phase 0 is **not complete** until these gates are passed. The current software cannot yet control the Mac.
