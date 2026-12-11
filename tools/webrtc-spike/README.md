# Native WebRTC dependency spike

This isolated Swift package tests whether the pinned `stasel/WebRTC` 159.0.0 binary can be resolved and used on this Mac. It does not send video or enable remote access. The main Xcode app remains dependency-free until the binding is validated.

From the repository root:

```sh
sh tools/webrtc-spike/run.sh
```

The script uses a repository-local SwiftPM cache because this workspace restricts writes to the normal user cache. It sets the framework search path when running the SwiftPM-built executable. A shipping Xcode app must embed/sign the framework properly; this script does not validate packaging.

The binary is a community build of upstream WebRTC. Review its release provenance, license, and update cadence before shipping. See [the package repository](https://github.com/stasel/WebRTC).
