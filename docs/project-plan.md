# MacRemote — detailed project plan

**Prepared:** 11 December 2026
**Purpose:** a personal, phone-first remote control app for one Mac
**Source:** the nine-page *MacRemote: Control Your Mac From Your Phone — Project Plan* supplied by the project owner. This plan carries its goals, features, architecture, roadmap, tests, risks, and future ideas forward, with prerequisites and build decisions added.

## 1. Product definition

MacRemote lets a paired phone view and control a powered-on, online Mac from another network. The phone client is a Progressive Web App (PWA); a native Swift agent runs on the Mac. The target experience includes full-screen and single-window viewing, pointer and keyboard control, text clipboard exchange, and access to explicitly allowed files. The design should work over home Wi-Fi and, after the internet milestone, mobile data.

**Version 1 success criteria**

1. A paired phone can connect to the Mac over both local Wi-Fi and mobile data, see the screen, and use mouse and keyboard controls.
2. On good networks, interaction feels responsive; measure click-to-pixel latency against the original **under 100 ms target** rather than promising that result on every route. Target 30 fps first, then test 60 fps where hardware and network allow it.
3. Connection loss shows a clear state and reconnects after a short Wi-Fi/mobile switch without silently granting a new device access.
4. Text clipboard, limited-folder browsing, downloads, and uploads work without granting remote access to the whole filesystem.
5. The Mac owner can see an active-session indicator, disconnect immediately, revoke a phone, and inspect recent connection events.

**Version 1 exclusions from the source plan:** Windows and Linux hosts, multi-user management, and waking a fully sleeping or powered-off Mac over the internet. **Later options:** Mac audio, microphone passthrough, virtual phone-shaped display, native phone apps, multiple monitors, session recording, view-only links, and an always-on wake helper.

The source plan calls for a **₹0 stack** and eventual free/open-source release. Treat zero cost as a constraint to validate, especially for TURN relay bandwidth, rather than a guaranteed property. Start the personal project in a **private GitHub repository**; publishing the code and choosing an open-source license are separate release steps.

**Positioning carried from the source plan:** Chrome Remote Desktop, TeamViewer, AnyDesk, Splashtop, RemotePC, Jump Desktop, Screens, Workbench, ReMac, Remote Mac, Single Remote, and Overhand are comparison points; Termius and Blink Shell cover terminal-only access. The proposed advantages are a phone-first control layout, single-window capture, optional phone-shaped display, peer-to-peer encrypted transport with self-hostable relay, built-in files and clipboard, and free/open-source availability. Validate these claims during benchmarking: some competitors may have changed since the source plan was written. The project also serves as a learning and portfolio exercise in real-time networking, macOS systems programming, security, and full-stack development.

## 2. Decisions and prerequisites before coding

| Area | Action before implementation | Done when |
| --- | --- | --- |
| Devices | Record Mac model, CPU, RAM, macOS version, screen count, phone models, mobile OS/browser versions, and the home network. Confirm the Mac can remain on AC power and online. | A `docs/test-matrix.md` lists the actual devices and minimum supported versions. |
| Toolchain | Install a compatible Xcode and Command Line Tools, Git, a supported Node.js LTS version, a Node package manager (`npm` is enough), and a browser with WebRTC diagnostics. Check `xcodebuild`, `swift`, `git`, and `node` locally. | A clean checkout builds on the developer Mac using documented commands. |
| Accounts | Have a GitHub account. Choose a static PWA host and an eventual signaling host only after the local prototype. A free Apple account suffices for local Xcode development; assess paid Apple Developer membership if distributing a signed/notarized Mac app later. | Account needs and any costs are recorded before deployment. |
| Scope | Write one-page user journeys: first-run permissions, pairing, starting a session, switching network, moving/clicking/typing, clipboard, file transfer, and revocation. Define the first supported browser (suggest iPhone Safari if that is the owner's phone), then add Android Chrome. | Each journey has an observable acceptance test. |
| Feasibility | Run tiny experiments for ScreenCaptureKit capture, VideoToolbox H.264 output, WebRTC native peer integration, CGEvent injection, and phone-browser playback. | The architecture choice is backed by a working local video and input spike. |
| Threat model | Document assets (screen, input, clipboard, files, device keys), attacker abilities (stolen QR, hostile signaling server, lost phone, malicious file path), and trust boundaries. | Security controls in §7 map to concrete threats. |
| Cost | Set a monthly budget of ₹0, usage alerts, and a relay bandwidth cap. Check the selected providers' current free-tier terms before committing. | A cost sheet names hosting, signaling, STUN/TURN, domains, CI, and expected usage. |
| Legal/distribution | Keep the repo private while it contains personal settings or test recordings. Before a public release, select a license, check bundled WebRTC/library licenses, and remove private addresses and captures. | Public release checklist is complete. |

**Minimum proof-of-concept gate:** Stream an H.264-encoded Mac display to the actual target phone browser over local Wi-Fi, with measured latency and CPU use. The original plan names a Swift WebRTC package, but library packaging, binary size, codec handoff, and maintenance must be verified before committing to that integration. If that native binding fails, evaluate another maintained WebRTC binding or a small native bridge, then record the decision in `docs/adr/`.

## 3. GitHub and development foundation

Create a **private** GitHub repository named `macremote` (or another available name) with one monorepo. Keep source, protocol definitions, tests, and deployment documentation together:

```text
macremote/
  apps/mac-agent/          Swift app/agent and Xcode project
  apps/phone-web/          PWA, phone controls, service worker
  services/signaling/      WebSocket signaling implementation
  packages/protocol/       Versioned message schema and examples
  docs/                    Architecture, threat model, setup, ADRs, test matrix
  infra/                   Deployment config and coturn examples, no secrets
  .github/workflows/       Build, lint, and test workflows
  README.md
  LICENSE                 Add only when open-sourcing
  .gitignore
  .env.example
```

Repository setup checklist:

1. Initialize Git, set `main` as the default branch, push a README explaining the project and current status, and use short feature branches and pull requests even if working alone. Do not commit local recordings, certificates, TURN credentials, `.env` files, signing material, device keys, or generated build files.
2. Add `.gitignore` entries for Xcode/DerivedData, Swift build output, `node_modules`, coverage, local env files, and screen captures. Add `.env.example` with **names and dummy values only**.
3. Add `CONTRIBUTING.md` with local build steps, `SECURITY.md` with private vulnerability reporting instructions, `docs/architecture.md`, `docs/threat-model.md`, `docs/decisions.md`, and an issue/PR template. Add a license when the public-release decision is made.
4. Define `main` as releasable. Enable available branch rules: PR review, passing checks, and blocked force pushes. Enable dependency alerts and secret protection features available to the repository/account; GitHub feature availability depends on plan and visibility. [GitHub rulesets](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets), [security settings](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/enabling-features-for-your-repository/managing-security-and-analysis-settings-for-your-repository).
5. Pin dependency versions and commit lockfiles. Configure CI to build/test the Swift target on macOS, lint/test/build the web and signaling code, run protocol checks, and scan dependencies. Keep deploy credentials in GitHub environment secrets with the least required access; separate staging from production.
6. Use issue labels such as `phase-0`, `mac`, `web`, `signaling`, `security`, `test`, and `docs`. Make a milestone for each roadmap phase below. Record architectural trade-offs in short ADRs, especially WebRTC binding, signaling host, identity model, and file permissions.
7. Before any public deployment, add a staging environment, manual rollback procedure, health check, and a way to disable pairing/signaling without losing device revocation data.

## 4. Architecture and data flow

```text
Phone PWA  <-- WebRTC media + data channels -->  Swift Mac agent
    |                    ICE                       |
    +------ WSS signaling service ----------------+
                       |
                STUN; TURN if needed
```

The Mac agent captures a chosen display or window with **ScreenCaptureKit**, encodes H.264 using **VideoToolbox**, and sends it as a WebRTC media track. The phone sends pointer, click, key, and shortcut messages over data channels. Separate channels carry reliable control/file messages and low-latency pointer movement. File data moves in bounded chunks with backpressure, integrity checks, and resume support. Text clipboard messages are explicit and versioned. [Apple ScreenCaptureKit](https://developer.apple.com/documentation/ScreenCaptureKit), [WebRTC data channels](https://developer.mozilla.org/en-US/docs/Web/API/WebRTC_API/Using_data_channels).

The signaling service relays authenticated offers, answers, and ICE candidates and holds only short-lived connection state. It is **not** a media server or a place for files. STUN helps peers discover a direct path; TURN relays encrypted WebRTC traffic when direct connection fails. A TURN operator still sees connection metadata and carries bandwidth, even though WebRTC media/data remain encrypted. Signaling must authenticate devices and bind the negotiated WebRTC fingerprint to the paired identity; encryption alone does not prove who is on the other end.

**Deployment decision:** use a local Node.js WebSocket server during development because it matches the source plan. For public internet signaling, either deploy that Node service on a host supporting persistent WebSockets or implement the same protocol on Cloudflare Workers **with a Durable Object and WebSocket hibernation**. Do not assume ordinary stateless Workers or a static Pages site can host the unchanged Node server. [Cloudflare WebSocket guidance](https://developers.cloudflare.com/workers/best-practices/). Host the PWA over HTTPS on a static provider after testing the current free limits. Tailscale is a useful personal fallback/private-network mode, subject to its current plan terms. [Tailscale plans](https://tailscale.com/pricing).

## 5. Component design and build order

### Mac agent

- Make a small signed app or menu-bar host around the Swift agent so it can guide permission grants, show pairing QR codes, indicate active sessions, and offer **Disconnect**, **Revoke device**, and **Launch at login** controls. A command-line spike is fine for the first frame; the usable app needs stable identity and permission onboarding.
- Use ScreenCaptureKit display/window filters. Start with one display. Add a window picker once full-display streaming works. Handle display changes, protected/blank content, scaling, and cursor metadata. Apple's sample demonstrates display and window capture and notes that a permission change can require app restart. [Apple capture sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos).
- Encode H.264 first for broad browser compatibility. Test real-time VideoToolbox settings, keyframe interval, resolution scaling, and 30/60 fps. Add HEVC only after checking target-browser compatibility and a measured benefit.
- Send pointer position separately if feasible, then draw a local cursor overlay on the phone. Test the cursor shape path; keep a basic pointer overlay if shape forwarding is too expensive.
- Translate normalized touch coordinates through video crop/scale and display bounds into Mac coordinates. Apply input only from the active authorized session. Support mouse buttons, scroll, drag, key-down/up, modifiers, and shortcuts. Rate-limit pointer events and release held keys/buttons on disconnect.
- Request Screen Recording permission for capture, Accessibility for input, and only necessary Files and Folders access for chosen folders. Check Accessibility trust with `AXIsProcessTrustedWithOptions`. Use a user-facing setup screen and clear recovery steps if access is denied. [Apple Accessibility trust](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions).
- Keep the Mac awake **only during an active session** with a power assertion, release it on every exit path, and document that sleep/offline state prevents new remote connections. Add login startup using supported `SMAppService` once the app packaging is stable. [Apple SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice).

### Phone PWA

- Build a responsive full-screen viewer with connection status, quality controls (auto/manual resolution, frame rate, bitrate), a touch mode toggle, display/window choice, active-session timer, and a visible disconnect control. Avoid caching screen frames or private clipboard/file content in the service worker.
- Implement the original gesture map: one-finger pointer/drag, tap left-click, two-finger tap or long-press right-click, two-finger scroll, pinch to zoom, and a three-finger shortcut for desktop/Mission Control after browser gesture conflicts are tested. Include Esc, Tab, Ctrl, Option, Command, arrows, and function keys in an on-screen keyboard row.
- Pair by QR code. Store the phone's private device key in browser storage with clear recovery/re-pair behavior; do not place a reusable credential inside the QR. An iOS/Android PWA may lose local data or behave differently in background, so test install and resume behavior on the actual phone.
- Design clipboard as **tap-to-copy / tap-to-paste** on the phone first. Browser clipboard access requires HTTPS and often a recent user action, especially on Safari; continuous silent two-way sync is therefore a stretch for a PWA. Mac-side clipboard change detection can still prepare text for an explicit phone action. [MDN Clipboard API](https://developer.mozilla.org/en-US/docs/Web/API/Clipboard_API).

### Signaling, protocol, and relay

- Define versioned JSON messages (`hello`, `pair-request`, `pair-approve`, `offer`, `answer`, `ice`, `session-end`, `error`) with max lengths, schema validation, expiration, and explicit state transitions. Keep a separate binary file-chunk format.
- Use WSS for signaling, short-lived pairing tokens, authenticated devices, replay protection, rate limits, and bounded message queues. Avoid storing screen, input, clipboard, or files on the server. Test server restart and reconnect.
- Start with a documented public STUN configuration and test a direct connection from mobile data. Add coturn only when strict-network tests show it is needed, and use short-lived TURN credentials plus usage monitoring. Free hosting and TURN capacity can change; verify current offers before deployment. Preserve a Tailscale mode if relay costs exceed the ₹0 limit.

### File browser and transfer

- The Mac owner selects an allowlist of folders. Show only allowed roots on the phone. Canonicalize paths and reject traversal, symlink escape, hidden/private locations outside the roots, and unexpected file types/operations. Do not follow a user-controlled path outside the selected roots.
- Support listing, download, and upload into an allowed destination. Prompt before overwrite. Stream chunks with a size cap, transfer ID, checksum, progress, cancellation, and resume where practical; never load a large file fully into memory. Keep file access disabled until pairing and session authorization are complete.

## 6. Roadmap and exit gates

| Phase | Work | Exit gate |
| --- | --- | --- |
| **0 — foundation (before week 1)** | Inventory devices, choose target OS/browser, create the GitHub repo and docs, set up CI, write threat model and protocol outline, run permission/codec/WebRTC spikes. | A clean clone builds; video integration is proven on the real phone or the architecture decision is revised. |
| **1 — local video (weeks 1–2)** | ScreenCaptureKit capture, VideoToolbox H.264, WebRTC media track, browser viewer on home Wi-Fi; measure latency/CPU/fps. | Live Mac screen is visible on the phone; baseline metrics recorded. |
| **2 — local input (week 3)** | Data channels, coordinate mapping, CGEvent control, permission onboarding, disconnect safety. | Pointer, clicks, scroll, typing, modifiers, and shortcuts work locally; stuck input is released after disconnect. |
| **3 — internet and pairing (week 4)** | Local Node signaling protocol, WSS deployment choice, QR device pairing, identity binding, STUN/ICE, mobile-data test. | A paired phone connects from mobile data without router port forwarding; an unpaired phone is denied. |
| **4 — phone experience (weeks 5–6)** | Gestures, keyboard row, PWA installation, quality controls, stats, reconnect, explicit text clipboard actions. | Daily use on the target phone is comfortable; network switch recovers; clipboard behavior matches browser limits. |
| **5 — files and hardening (week 7)** | Allowed-folder browser and transfers, device approval/revocation, optional TOTP, session timeout, audit log, abuse controls. | File operations stay inside allowed roots; security tests and long-session test pass. |
| **6 — polish and conditional extras (week 8+)** | Add TURN if needed, auto-start, single-window picker, audio, packaging, docs, demos, public release preparation. Treat virtual display and native phone apps as separate research projects. | Release checklist passes and costs stay within the chosen limit. |

These are **planning estimates**, not a deadline. The WebRTC native integration and browser behavior are the schedule's largest unknowns. Keep a working vertical slice at the end of each phase.

The [Phase 0 foundation implementation plan](phase-0-plan.md) gives the ordered setup for the single Xcode/GitHub project, local scaffolding, CI, feasibility spikes, and clean-clone exit checks.

## 7. Security and privacy requirements

1. **Identity and pairing:** Generate long-lived device key pairs locally; QR code contains the Mac public identity and an expiring one-time pairing challenge. Require explicit Mac approval for a new phone. Confirm the phone and Mac keys and WebRTC fingerprint through the authenticated signaling flow. Never trust a device name as identity.
2. **Session authorization:** Only paired, non-revoked devices can request a session. Support one controlling phone at a time for version 1, owner approval for first connection from a new device, idle timeout, manual disconnect, and device revocation. Optional TOTP is a second factor, not a replacement for keys.
3. **Transport:** WSS for signaling; WebRTC's encrypted media/data transport for the session. No inbound Mac router forwarding and no VNC port 5900 exposure. Do not claim TURN means no server ever handles traffic: it may carry encrypted packets.
4. **Local secrets:** Store Mac private keys in Keychain and protect phone keys as far as browser storage permits. Plan for phone loss: revoke that device from the Mac and rotate keys if compromise is suspected. Keep secrets out of logs, crash reports, CI, and repository history.
5. **Least privilege:** Request system permissions when needed, use explicit file roots, and keep remote file operations separate from generic shell execution. Do not add a remote terminal in version 1.
6. **Audit and data minimization:** Log session start/end, paired device ID/name, approval/revocation, failures, and connection route, with bounded local retention. Never log screen pixels, key presses, clipboard text, file contents, pairing tokens, or private keys.
7. **Web hardening:** Restrict allowed origins, serve over HTTPS, set a strict Content Security Policy, keep third-party scripts out of the authenticated PWA, and use dependency scanning. Test malicious signaling payloads, stale tokens, spoofed identities, and file paths.

## 8. Test plan and performance budget

| Test group | Scenarios and evidence |
| --- | --- |
| Functional | First-run permissions; QR pair/re-pair/revoke; display/window selection; clicks, drag, right-click, scroll, keys, shortcuts; quality settings; clipboard buttons; folder listing and transfers. |
| Networks | Home Wi-Fi, phone hotspot, mobile 4G/5G, and one restrictive network if available; direct STUN path and TURN path; Wi-Fi-to-mobile switch; signaling restart; temporary loss and recovery. |
| Performance | Record capture-to-display and click-to-pixel latency, fps, bitrate, packet loss, Mac CPU/memory, phone battery impact, and TURN bytes. Use high-speed camera or frame timestamps for end-to-end latency; WebRTC stats for transport. Test 30 fps first, then 60 fps. |
| Reliability | Two-hour session, repeated connect/disconnect, Mac sleep/wake behavior, display resize, browser background/foreground, agent relaunch at login, missing permissions, and transfer interruption/resume. |
| Security | Expired/used QR, unpaired phone, revoked phone, forged signaling, replayed messages, oversized payload, path traversal and symlink escape, unauthorized upload, stale session, secret scan. |
| Compatibility | At least the owner's real phone/browser and Mac; add another mobile platform before calling the PWA cross-platform. Verify clipboard and PWA install behavior separately. |

Compare the experience with Chrome Remote Desktop and one paid tool as suggested by the source plan, using the same Mac, phone, and network. Record conditions with every result. A target is successful only when the measured value and test conditions are saved in `docs/benchmarks/`.

## 9. Risks and decisions to revisit

| Risk | Planned response |
| --- | --- |
| Native WebRTC integration is complex or unmaintained | Prove codec-to-track path in phase 0; choose a maintained binding based on a measured spike and document fallback. |
| Latency or CPU is too high | Hardware H.264, resolution scaling, local cursor, adaptive bitrate, bounded frame queue, measured tuning. |
| TURN is necessary but costs money | Measure relay use, cap bandwidth, verify current free quota, use Tailscale private mode if needed. |
| macOS permissions or sleep block remote access | Guided onboarding, clear status, launch at login, session-only power assertion, honest offline state. |
| Browser clipboard or background rules prevent seamless sync | Use explicit tap actions; offer a native client later if seamless behavior is essential. |
| Private virtual display API breaks | Keep it a stretch goal; ship display/window capture without it. Avoid making it a version 1 dependency. |
| Free hosting limits change | Keep signaling protocol portable and deployment config isolated; monitor usage and maintain a self-hostable option. |
| Remote-control security flaw | Threat model, pairing and session gates, path validation, dependency reviews, safe defaults, and a tested emergency disconnect. |

## 10. Release and later work

For **personal use**, release when the owner can install the Mac agent and PWA from documented steps, pair a phone, connect on mobile data, recover from network changes, revoke a lost phone, and use files without broad filesystem exposure. Provide a troubleshooting page for permissions, sleep, NAT/TURN, and browser limitations.

For a **public/open-source release**, add a selected license, dependency license audit, sanitized sample configuration, privacy/security documentation, signed/notarized Mac distribution plan, reproducible build instructions, release notes, demo without personal data, and an issue triage process. Public release should not be tied to the week-8 estimate.

Future backlog from the source plan: multi-monitor/display picker, audio and microphone, virtual secondary display, native iOS/Android clients, Windows/Linux agents, screen recording, view-only sharing, and an always-on wake helper. Reassess each for security and cost before scheduling it.

## 11. First ten concrete tasks

1. Record actual Mac/phone/browser versions and write the support matrix.
2. Create the private GitHub monorepo and add the files in §3.
3. Install and verify Xcode, Git, Node.js, and the package manager.
4. Write `docs/architecture.md`, `docs/threat-model.md`, and initial protocol messages.
5. Create a Swift app spike that captures one ScreenCaptureKit frame with the correct permission flow.
6. Encode repeated frames with VideoToolbox H.264 and log fps, CPU, and output size.
7. Prove the native WebRTC peer sends those frames to the actual phone browser on local Wi-Fi.
8. Build a minimal browser viewer and measure first-frame and click-to-pixel latency.
9. Add an input data channel and one pointer/click path, then test Accessibility onboarding.
10. Open issues for the remaining phase gates, with acceptance tests and dependencies.

**Research note:** current platform and hosting details were checked against Apple, MDN, Cloudflare, GitHub, and Tailscale documentation linked at the relevant decisions above. Recheck service limits and browser behavior when each deployment phase begins.
