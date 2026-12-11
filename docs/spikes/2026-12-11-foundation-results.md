# Foundation spike results — 11 December 2026

| Check | Result | Evidence / next action |
| --- | --- | --- |
| Xcode project build and launch | Passed | `xcodebuild` built the macOS app with `CODE_SIGNING_ALLOWED=NO`; `Info.plist` includes the screen capture usage description. The shared project opened in Xcode and the MacRemote status window launched on this Mac. |
| Phone web scaffold | Passed | Node test serves the page and rejects an unknown path. |
| Local signaling | Passed | Node test verifies `/health` and a WebSocket `hello`/`hello-ack` exchange. Server binds to loopback only. |
| GitHub | Passed | One private repo at `yugkhandelwal/macremote`; both pushed Linux workflows succeeded. Main rules prevent deletion and force pushes; dependency alerts and automated fixes enabled. |
| Fresh clone | Passed for build/tests | Cloned from GitHub, built the Xcode app, and passed both Node suites. GUI launch still needs a normal desktop run. |
| Native WebRTC dependency | Partial pass | Pinned 159.0.0 XCFramework built; an executable instantiated the peer factory. No media track or phone playback yet. |
| VideoToolbox H.264 | Blocked in automation runtime | Synthetic frame buffer created; `VTCompressionSessionCreate` returned `-12903`. Run the probe in normal Terminal and record output. |
| ScreenCaptureKit single frame | Compiles, runtime not yet tested | Open the Mac app and choose **Check Screen Capture**; grant macOS permission if prompted. Record dimensions or error without saving screen content. |
| Accessibility | Compiles, runtime not yet tested | In the running Mac app, choose **Check Accessibility**, then **Test Pointer Event** after permission is granted. The event probe moves one pixel and restores the pointer; no remote input is accepted. |
| iPhone Safari/Chrome | Pending | Owner confirmed iPhone 13 Pro Max with current iOS; exact versions and real phone WebRTC result remain to be recorded. A phone-accessible HTTPS origin is likely needed for secure-context browser APIs; do not expose the unauthenticated Phase 0 signaling service. |

These results establish the repository and build foundation. They do **not** close the Phase 0 media feasibility gate.
