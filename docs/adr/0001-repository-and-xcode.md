# ADR 0001 — one repository and macOS Xcode app

**Status:** accepted for Phase 0.

One Git repository stores the Mac app's `.xcodeproj`, phone web client, local signaling service, protocol examples, and documentation. GitHub is the remote of this repository, not a second project. The Mac app is a native AppKit status window in Xcode, bundle ID `com.yugkhandelwal.MacRemote`, deployment target macOS 15.0. The code has no package dependencies.

The status window is intentionally small. It supports explicit permission probes and keeps remote control disabled until pairing and security are built. An initial SwiftUI prototype could not be verified in this restricted build environment because Xcode's macro plugin sandbox failed; AppKit compiled successfully. Future UI work can be revisited after running Xcode interactively.
