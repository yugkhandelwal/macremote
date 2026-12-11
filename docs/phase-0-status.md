# Phase 0 status

## Completed locally

- One Git repository and buildable Xcode Mac app under `apps/mac-agent`.
- Local phone web scaffold and localhost signaling hello protocol, with automated Node tests.
- Initial architecture, threat model, cost, test matrix, and ADR documentation.
- CI workflow: Linux tests on push/PR and manual macOS build.

## Still required for Phase 0 exit

- Verify a **fresh GitHub clone** builds and runs the Mac app.
- Open the app interactively and grant/test Screen Recording and Accessibility permissions. Only the screen-capture one-frame probe is implemented; no remote input is sent.
- Encode captured frames with VideoToolbox H.264 and record measurements.
- Select and integrate a maintained native WebRTC path; show video on the owner's real phone over local Wi-Fi and record latency/CPU.
- Record phone model/browser and Mac display configuration in `docs/test-matrix.md`.
- Confirm GitHub repository rules, security features, and CI usage settings after remote creation.

Phase 0 is **not complete** until these gates are passed. The current software cannot yet control the Mac.
