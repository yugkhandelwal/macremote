# Test matrix

| Item | Observed / selected | Status |
| --- | --- | --- |
| Development Mac | Mac16,1; Apple M4; 16 GB; arm64 | Observed locally |
| macOS | 27.2.1 | Observed locally |
| Xcode | 27.2 (27B52) | Observed locally |
| Node.js | 26.3.0 | Observed locally |
| Initial app deployment target | macOS 15.0 | Chosen for ScreenCaptureKit sample baseline; validate on actual oldest supported Mac |
| Phone model / OS | iPhone 13 Pro Max; latest iOS per owner | Exact version to capture during device test |
| Phone browser / version | Safari and Chrome on iPhone; versions pending | Browsers confirmed by owner; test Safari first, then Chrome |
| Mac display count/resolution | First captured display: 1512 × 982; total count pending | ScreenCaptureKit button result on this Mac |
| Local Wi-Fi | Mac sender and iPhone connected; owner saw moving synthetic video on 12 December 2026 | Playback confirmed; latency and decoded-frame count pending |
| Live screen over Wi-Fi (Phase 1) | Real screen on iPhone Safari at 1184 × 768, up to 30 fps, 4–5% Mac CPU, 4–14 ms round trip | Passed 12 December 2026 |
| Mobile data / restrictive network | Later phases | Not Phase 0 |

Record each spike's date, network, frame size, fps, bitrate, CPU, and visible result in `docs/spikes/` without storing personal screen images.
