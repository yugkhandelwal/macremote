# Phase 0 status

## Completed locally

- One Git repository and buildable Xcode Mac app under `apps/mac-agent`.
- Local phone web scaffold and localhost signaling hello protocol, with automated Node tests.
- Initial architecture, threat model, cost, test matrix, and ADR documentation.
- CI workflow: Linux tests on push/PR and manual macOS build.
- Private GitHub repository `yugkhandelwal/macremote`; first foundation workflow passed.
- Pinned `stasel/WebRTC` 159.0.0 resolves, builds, and creates a native peer factory in the isolated spike.
- A synthetic VideoToolbox H.264 probe compiles, but cannot create a compression session in the restricted automation runtime (`-12903`).

## Still required for Phase 0 exit

- Verify a **fresh GitHub clone** builds and runs the Mac app.
- Open the app interactively and grant/test Screen Recording and Accessibility permissions. Only the screen-capture one-frame probe is implemented; no remote input is sent.
- Run the H.264 probe in a normal Terminal, then encode captured frames and record measurements.
- Integrate the validated native WebRTC dependency into a video sender; show video on the owner's iPhone 13 Pro Max over local Wi-Fi and record latency/CPU.
- Record the exact iOS/browser versions and Mac display configuration in `docs/test-matrix.md`.
- Confirm GitHub repository rules and CI usage settings. Dependency alerts were enabled; private-repo branch rules depend on the account plan.

Phase 0 is **not complete** until these gates are passed. The current software cannot yet control the Mac.
