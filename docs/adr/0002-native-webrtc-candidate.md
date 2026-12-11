# ADR 0002 — provisional native WebRTC package

**Status:** provisional. Phase 0 dependency integration passed; video transport remains unproven.

The isolated `tools/webrtc-spike` package pins [`stasel/WebRTC` 159.0.0](https://github.com/stasel/WebRTC/releases/tag/159.0.0). Its 46 MB XCFramework resolved and compiled on the Apple M4 development Mac with Xcode 27.2. The executable instantiated `RTCPeerConnectionFactory` and a peer connection. The main Xcode app stays dependency-free until actual frame delivery and packaging are verified.

Before accepting this package for the app, inspect release provenance and license notices; send a frame from the native peer to Safari on the owner's iPhone; measure latency and CPU; verify framework embedding/signing in the Xcode app; test device restart and dependency reproducibility. If those fail, compare another maintained binary or a source build. A successful import alone is not proof of usable video transport.
