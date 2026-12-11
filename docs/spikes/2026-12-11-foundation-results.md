# Foundation spike results — 11 December 2026

| Check | Result | Evidence / next action |
| --- | --- | --- |
| Xcode project build and launch | Passed | `xcodebuild` built the macOS app with `CODE_SIGNING_ALLOWED=NO`; `Info.plist` includes the screen capture usage description. The shared project opened in Xcode and the MacRemote status window launched on this Mac. |
| Phone web scaffold | Passed | Node test serves the page and rejects an unknown path. |
| Local signaling | Passed | Node test verifies `/health` and a WebSocket `hello`/`hello-ack` exchange. Server binds to loopback only. |
| GitHub | Passed | One private repo at `yugkhandelwal/macremote`; both pushed Linux workflows succeeded. Main rules prevent deletion and force pushes; dependency alerts and automated fixes enabled. |
| Fresh clone | Passed for build/tests | Cloned from GitHub, built the Xcode app, and passed both Node suites. GUI launch still needs a normal desktop run. |
| Native WebRTC dependency | Partial pass | Pinned 159.0.0 XCFramework built; an executable instantiated the peer factory. No media track or phone playback yet. |
| VideoToolbox H.264 | Command check failed; app check pending | Synthetic frame buffer created; `VTCompressionSessionCreate` returned `-12903` on an earlier command run and `-12908` on this run. `-12908` is `kVTCouldNotFindVideoEncoderErr`. An in-app **Check H.264 Encoder** button now compiles, but its result could not be read from the GUI automation session. |
| ScreenCaptureKit single frame | Passed | The Mac app's **Check Screen Capture** button reported a 1512 × 982 frame. No screen image was saved. |
| Accessibility and local CGEvent | Passed at app level | **Check Accessibility** reported permission granted; **Test Pointer Event** reported a one-pixel move and restoration. Actual pointer movement was not independently measured. No remote input is accepted. |
| iPhone Safari/Chrome | Pending | Owner confirmed iPhone 13 Pro Max with current iOS; exact versions and real phone WebRTC result remain to be recorded. A phone-accessible HTTPS origin is likely needed for secure-context browser APIs; do not expose the unauthenticated Phase 0 signaling service. |

These results establish the repository and build foundation. They do **not** close the Phase 0 media feasibility gate.
