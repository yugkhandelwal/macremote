# Native WebRTC dependency spike

This Swift package tests the pinned `stasel/WebRTC` 159.0.0 binary on this Mac. Its LAN demo sends synthetic colors to a phone; it does not capture the screen or enable remote control. The Xcode app now also includes the package for the synthetic sender test.

From the repository root:

```sh
sh tools/webrtc-spike/run.sh
```

The script uses a repository-local SwiftPM cache because this workspace restricts writes to the normal user cache. It sets the framework search path when running the SwiftPM-built executable. A shipping Xcode app must embed/sign the framework properly; this script does not validate packaging.

The binary is a community build of upstream WebRTC. Review its release provenance, license, and update cadence before shipping. See [the package repository](https://github.com/stasel/WebRTC).

## Synthetic LAN video test

For a command-line experiment, run `sh tools/webrtc-spike/run-lan-demo.sh` from the repository root. For an Xcode app experiment, run `node tools/webrtc-spike/lan-demo-server.mjs` from the repository root, launch the MacRemote scheme in Xcode, and click **Start WebRTC Demo**. Both paths print a tokenized URL for the iPhone. Both devices must be on the same Wi-Fi. Open the printed URL in Safari, tap **Connect** within five minutes, and look for the moving color pattern. Then repeat in Chrome on iPhone if Safari works. The server expires after ten minutes and the native sender stops after thirty seconds of frames. The Xcode app path encoded video on this Mac; the restricted command-line path did not.

This is an **experiment with synthetic pixels only**. It neither captures the Mac screen nor accepts input. The page is served over plain HTTP on the local network; it may fail if the phone browser requires a secure context for its WebRTC APIs. Do not forward port 8788 or use the demo on an untrusted network. The token is a temporary access check, not production pairing or end-to-end authentication.
