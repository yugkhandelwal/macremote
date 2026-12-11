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
- Pinned `stasel/WebRTC` 159.0.0 resolves, builds, and creates a native peer factory in the isolated spike.
- A synthetic VideoToolbox H.264 probe compiles, but command runs could not create a compression session (`-12903` and later `-12908`). An in-app encoder button has been added and builds, but its runtime result is not yet verified.

## Still required for Phase 0 exit

- Run the new **Check H.264 Encoder** button in the Xcode app and record its result, then encode captured frames and record measurements.
- Integrate the validated native WebRTC dependency into a video sender; show video on the owner's iPhone 13 Pro Max over local Wi-Fi and record latency/CPU.
- Record the exact iOS/browser versions and Mac display configuration in `docs/test-matrix.md`.
- Confirm the account's GitHub Actions billing cap or usage alert so private-repo workflows remain within the ₹0 budget.

Phase 0 is **not complete** until these gates are passed. The current software cannot yet control the Mac.
