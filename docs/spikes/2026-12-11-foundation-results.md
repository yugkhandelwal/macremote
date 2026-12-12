# Foundation spike results — 11 December 2026

| Check | Result | Evidence / next action |
| --- | --- | --- |
| Xcode project build and launch | Passed | `xcodebuild` built the macOS app with `CODE_SIGNING_ALLOWED=NO`; `Info.plist` includes the screen capture usage description. The shared project opened in Xcode and the MacRemote status window launched on this Mac. |
| Phone web scaffold | Passed | Node test serves the page and rejects an unknown path. |
| Local signaling | Passed | Node test verifies `/health` and a WebSocket `hello`/`hello-ack` exchange. Server binds to loopback only. |
| GitHub | Passed | One private repo at `yugkhandelwal/macremote`; both pushed Linux workflows succeeded. Main rules prevent deletion and force pushes; dependency alerts and automated fixes enabled. |
| Fresh clone | Passed for build/tests | Cloned from GitHub, built the Xcode app, and passed both Node suites. GUI launch still needs a normal desktop run. |
| Native WebRTC dependency | Synthetic playback passed | Pinned 159.0.0 XCFramework built into the Xcode app. A synthetic track connected to iPhone Safari; sender reported 417 VideoToolbox encoded frames, 994 packets, and 905,368 video bytes in 30 seconds at 640 × 360. On 12 December 2026 the owner saw the moving pattern on the iPhone while the sender encoded 221 frames and sent 502 packets (360,315 bytes) in 30 seconds, about 7 fps. The app was launched in the background; the cause of the low rate is unconfirmed. Phone decoded-frame count is pending. |
| VideoToolbox H.264 | App check passed | The Xcode app reported one 640 × 360 encoded frame of 763 bytes, confirmed in its window. Restricted command runs returned `VTCompressionSessionCreate` errors `-12903` and `-12908`; the latter is `kVTCouldNotFindVideoEncoderErr`. |
| ScreenCaptureKit single frame | Passed | The Mac app's **Check Screen Capture** button reported a 1512 × 982 frame. No screen image was saved. |
| Accessibility and local CGEvent | Passed at app level | **Check Accessibility** reported permission granted; **Test Pointer Event** reported a one-pixel move and restoration. Actual pointer movement was not independently measured. No remote input is accepted. |
| iPhone Safari/Chrome | Synthetic playback confirmed | Owner confirmed iPhone 13 Pro Max with latest iOS. Safari on a local HTTP page created a WebRTC connection and received a video track, but earlier command-line sender runs produced a black screen with zero encoded frames. The Xcode sender encoded and sent frames; the owner confirmed visible playback on 12 December 2026. Chrome and exact browser versions are pending. The temporary LAN demo uses a short-lived token and synthetic pixels only. |

These results establish the repository and build foundation. They do **not** close the Phase 0 media feasibility gate.
