# MacRemote — Phase 0 foundation implementation plan

**Companion to:** [MacRemote detailed project plan](project-plan.md)
**Phase goal:** create one buildable local project, open its Mac app in Xcode, back the entire project with one private GitHub repository, and prove the riskiest technical path before Phase 1.
**Estimated effort:** 5–10 focused development days; the WebRTC spike can extend this.

## 1. What “the same project in Xcode and GitHub” means

Use **one local `macremote` folder and one Git repository**. The Xcode project lives inside that folder. GitHub holds the remote copy of the same files. Xcode is the editor/build tool for the Mac app; it is not a separate repository. The phone PWA and signaling service live alongside the Xcode project in the same GitHub repo.

```text
macremote/                         ← Git repository root; GitHub repo: macremote
├── apps/
│   ├── mac-agent/
│   │   └── MacRemote/              ← Xcode-created project folder
│   │       ├── MacRemote.xcodeproj
│   │       ├── MacRemote/          ← SwiftUI app sources and assets
│   │       └── MacRemoteTests/     ← if test target is created
│   └── phone-web/                  ← browser/PWA skeleton
├── services/signaling/            ← Node.js WebSocket skeleton
├── packages/protocol/             ← message schema and examples
├── docs/                         ← plans, decisions, setup, security, tests
├── infra/                        ← later deployment templates; no credentials
├── .github/workflows/            ← CI
├── .gitignore
├── .env.example
└── README.md
```

The exact inner folders may vary with Xcode's current template. Keep **`MacRemote.xcodeproj` under `apps/mac-agent/`**, keep **only one `.git` at the root**, and document the actual path in the README. Do not create one GitHub repo for the Xcode app and another for the web app.

## 2. Phase 0 acceptance criteria

Phase 0 is finished when all of these are true:

- The owner's actual Mac, phone, OS/browser versions, and target macOS deployment version are recorded.
- A clean clone of the private GitHub repo opens the Mac app in Xcode and builds locally.
- The Mac app launches and displays a simple status screen. It has a stable app name and bundle identifier.
- The PWA and signaling service each start locally using README commands, even if they only show a placeholder or health check.
- CI checks the code/docs without requiring paid usage; a Mac build runs locally and, if enabled on GitHub, within a monitored private-repo Actions budget.
- A one-frame ScreenCaptureKit capture, H.264 encode, WebRTC browser playback, and basic CGEvent permission/input spikes have written results. The WebRTC path must be demonstrated on the owner's **real phone over local Wi-Fi**, or an ADR documents the blocker and the revised transport choice.
- The architecture, threat model, cost assumptions, and open decisions are committed. No keys, recordings, or personal network details are pushed.

**Boundary:** Phase 0 proves feasibility. A stable 30–60 fps stream, gestures, pairing, internet access, files, and polished UI belong to later phases.

## 3. Ordered implementation checklist

### Step 0 — inventory and decisions

1. Record Mac model/CPU, RAM, macOS version, Xcode version, display configuration, phone model, phone OS, browser, and Wi-Fi/router conditions in `docs/test-matrix.md`. Choose the **first** phone/browser combination to support. Add a second browser as a later test target.
2. Check toolchain locally: `xcodebuild -version`, `xcode-select -p`, `swift --version`, `git --version`, `node --version`, `npm --version`, and `gh --version`. Use a Node version supported by the selected dependencies; pin it in `.nvmrc` or an equivalent tool-version file and state it in README.
3. Decide a unique reverse-DNS bundle identifier such as `com.<your-identifier>.MacRemote`. Record it in `docs/decisions.md`; avoid changing it casually because macOS permission grants attach to app identity. Pick a minimum macOS version based on the actual Mac and required APIs, rather than the latest version by default.
4. Write a short scope note: one Mac, one controlling phone, display capture first, local Wi-Fi proof first, private repo, ₹0 budget. The original plan's virtual display, audio, and TURN server are outside Phase 0.

**Output:** `docs/test-matrix.md`, `docs/decisions.md`, a pinned Node version, and an explicit minimum OS/browser target.

### Step 1 — create the single local Git repository

In a parent directory chosen for the real project, create `macremote` and initialize Git **before opening Xcode's new-project wizard**. These commands describe the sequence; run them from the intended parent directory:

```sh
mkdir macremote
cd macremote
git init -b main
mkdir -p apps/mac-agent apps/phone-web services/signaling packages/protocol docs/adr infra .github/workflows
```

Create `README.md`, `.gitignore`, and `.env.example` before the first commit. The README should say what each folder is, how to open the Xcode project, how to run local services, and what Phase 0 does. Ignore `DerivedData`, `.build`, `build`, `node_modules`, coverage output, `.DS_Store`, `xcuserdata`, `*.xcuserstate`, `.env` variants, captures, and local credentials. **Do track** `.xcodeproj/project.pbxproj`, shared schemes, source files, package manifests, and lockfiles.

Use a root `.gitignore` because it covers the whole monorepo. Check `git status --short` before every commit. A `.gitkeep` file can preserve otherwise empty scaffold directories. Do not put the original personal PDF in the public-facing source tree; copy the planning content into `docs/` if useful, with private details removed.

**Output:** one root `.git`, tracked scaffolding, and no nested `.git` directories.

### Step 2 — create the Mac app in Xcode inside that repository

1. Open Xcode → **File > New > Project** → **macOS > App**. Use product name **MacRemote**, language **Swift**, and interface **SwiftUI**. Skip persistence/storage options until needed.
2. Set the chosen organization identifier so the bundle ID is stable. Choose the minimum macOS deployment target from Step 0. If Xcode asks for a Team, use the personal development team for local work if appropriate. Apple says a macOS app generally does not need signing setup merely to run locally unless it adds capabilities that require provisioning. [Apple: create an Xcode app project](https://developer.apple.com/documentation/xcode/creating-an-xcode-project-for-an-app), [Apple: run a macOS app locally](https://developer.apple.com/documentation/Xcode/running-your-app-on-simulated-or-physical-devices).
3. Save the project **inside `macremote/apps/mac-agent/`**. If Xcode creates a `MacRemote` subfolder, leave it there. In the save sheet, **turn off “Create Git repository on my Mac”** because the outer `macremote` folder already has the one Git repository. Apple's source-control documentation confirms Xcode can create its own repository when that option is selected. [Apple: Xcode source control](https://developer.apple.com/documentation/xcode/configuring-your-xcode-project-to-use-source-control).
4. In the target settings, check Product Bundle Identifier, deployment target, Swift version, signing mode, and generated Info.plist. Keep signing credentials local. Add a plain app status view such as “MacRemote — Foundation build” and version/build text; do not request screen or accessibility permissions at app launch yet.
5. Build and run in Xcode on **My Mac**. Confirm the status window appears. Create a shared `MacRemote` scheme if the template did not make one, so command-line and CI builds can find it. Keep user-specific Xcode workspace data ignored.
6. From the Git root, run `git status --short` and confirm the `.xcodeproj` and Swift files appear. Use `git rev-parse --show-toplevel` to confirm Xcode's project sits under the intended root. Run `find . -name .git -type d` and confirm only `./.git` exists.

**Output:** `MacRemote.xcodeproj` and a locally running SwiftUI Mac app committed in the same repo as the rest of the project.

### Step 3 — scaffold the web, signaling, and protocol parts

1. `apps/phone-web/`: create a minimal static page with the title MacRemote, connection state placeholder, and a script module. Add a package manifest only if a bundler/linter is needed. Keep the Phase 0 page dependency-light; service worker/PWA install can wait until Phase 4.
2. `services/signaling/`: create a minimal Node.js service with a health endpoint and a local WebSocket echo or version handshake. Bind to localhost by default. Add a `package.json`, lockfile, and sample environment variables. No authentication or public deployment yet.
3. `packages/protocol/`: define protocol version `0` for experiments, message envelope fields (`version`, `type`, `requestId`, `sessionId`, `payload`), max message size, and examples for hello/offer/answer/ICE/error. Keep experiment messages clearly marked as unauthenticated; Phase 3 introduces real pairing and identity binding.
4. Add scripts or README commands to start the PWA and signaling service locally and a smoke check that the page loads and health endpoint responds. Make the developer loop reproducible without accounts or cloud services.

**Output:** all three folders contain runnable or reviewable foundations, and a clean clone has a documented start command for each.

### Step 4 — establish source-control workflow and GitHub remote

1. Set Git author name/email and authenticate GitHub CLI with `gh auth login` if needed. Review `git status` and `git diff --check` before the first commit. Commit the scaffold on `main`.
2. Create **one private GitHub repo from the existing local repo**, for example:

   ```sh
   gh repo create macremote --private --source=. --remote=origin --push
   ```

   If the name is taken or belongs to an organization, choose the owner/name deliberately. Do **not** initialize a separate GitHub README/license/gitignore in the web UI; the local repo already contains those files. GitHub documents the `--source` and visibility flow for pushing an existing repo. [GitHub: add local code to a repository](https://docs.github.com/en/migrations/importing-source-code/using-the-command-line-to-import-source-code/adding-locally-hosted-code-to-github).
3. Verify `git remote -v`, `git branch --show-current`, `git status --short`, and `gh repo view --web`. In GitHub, confirm the Mac `.xcodeproj`, PWA, signaling service, protocol folder, and docs all appear under **the same repository**.
4. Open the pushed `.xcodeproj` in Xcode. Make a harmless README or app-label change, commit it, push it, and verify the GitHub file updates. This proves the Xcode project and GitHub are connected through the same local Git history.
5. Add Phase 0 and later-phase milestones/issues. Configure available private-repo branch protection/rules, dependency alerts, and secret protection. Check current feature availability for the account plan. Use feature branches and pull requests for subsequent work.

**Output:** one private GitHub URL with the full monorepo and a verified round trip from local edit to GitHub.

### Step 5 — baseline documentation and security design

Write these short, concrete files before network features grow:

| File | Required content |
| --- | --- |
| `docs/architecture.md` | Mac agent, phone, signaling, STUN/TURN roles; media and control paths; local versus internet stages. |
| `docs/threat-model.md` | Assets, attacker actions, trust boundaries, device identity, hostile signaling, lost phone, malicious file paths, required mitigations. |
| `docs/test-matrix.md` | Real hardware, OS/browser versions, network cases, permission states, measurement method. |
| `docs/costs.md` | ₹0 goal; local development cost; hosting/TURN/CI assumptions and usage limits to recheck. |
| `docs/adr/0001-repository-and-xcode.md` | Why one monorepo, where the `.xcodeproj` lives, bundle ID, minimum OS target. |
| `CONTRIBUTING.md` and `SECURITY.md` | Clean-clone setup and safe private reporting route. |

Keep secrets, paired device keys, actual QR tokens, and screen recordings out of docs. The Phase 0 architecture is a **proposal** until the feasibility experiments confirm it.

### Step 6 — automate checks with a cost limit

Set up a small CI workflow for web/signaling formatting, static checks, and tests on changes to those folders. Add an Xcode build job **only after** confirming the private GitHub account's included Actions usage and billing settings. Private-repo GitHub-hosted macOS jobs draw from included compute and can incur charges when that is exhausted. [GitHub Actions billing](https://docs.github.com/en/actions/concepts/billing-and-usage), [GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners).

To honor the ₹0 target, initially run the Mac build locally on every change and make the hosted macOS job manual or restricted to pull requests, with usage alerts and no paid overage. A typical local verification command, adjusted to the actual generated project path, is:

```sh
xcodebuild -project apps/mac-agent/MacRemote/MacRemote.xcodeproj \
  -scheme MacRemote -destination 'platform=macOS' \
  -derivedDataPath .build/xcode CODE_SIGNING_ALLOWED=NO build
```

Also run `npm ci` and the declared scripts in each Node package. Commit lockfiles. CI should never require a developer certificate, Apple account token, TURN secret, or production deployment credential just to build.

**Output:** reproducible local checks and a GitHub workflow whose usage cannot silently break the budget.

### Step 7 — run small technical feasibility experiments

Keep each spike in a feature branch or clearly named experimental module. Record setup, code path, result, metrics, and a go/no-go decision in `docs/adr/` or `docs/spikes/`. Use a test window or non-sensitive screen content for capture.

| Spike | Smallest useful experiment | Decision evidence |
| --- | --- | --- |
| Screen capture | In the Mac app, request Screen Recording permission and capture a single display frame with ScreenCaptureKit. Restart after grant if the OS requires it. | Frame dimensions, capture time, permission/restart behavior, failure handling. [Apple sample](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos). |
| H.264 encode | Feed captured frames into VideoToolbox in real-time mode at a moderate phone-sized resolution. | Encoded frames, bitrate/fps/CPU measurements, first-frame delay. |
| Native WebRTC | Evaluate maintained Mac-compatible WebRTC integration and send encoded video to a browser on the same LAN. | Actual phone playback, library license/maintenance/binary size, codec compatibility, latency. This is the principal Phase 0 gate. |
| Input permission | Check Accessibility authorization and inject one deliberate click or pointer movement using CGEvent in a safe test context. | Permission UX, event correctness, cleanup. No unattended remote control in Phase 0. |
| Browser behavior | Open the local viewer on the target phone; test WebRTC media playback, orientation changes, and whether the page stays active during brief backgrounding. | Browser/version notes and constraints for the Phase 1 viewer. |

Use a **local-only** signaling path for the WebRTC spike. If the browser requires HTTPS or a trusted secure context for a tested feature, use a development certificate or local secure tunnel documented in the spike; do not deploy unauthenticated remote control to the internet to make the experiment work. The spike can use temporary/manual SDP exchange if that reduces setup, but document the method and replace it with the protocol service later.

The Phase 0 WebRTC decision should explicitly answer: Which library/binding? How does VideoToolbox output reach a WebRTC video track? Does the real phone decode H.264? What latency and Mac CPU were observed? What is the fallback if the integration is blocked?

## 4. Recommended commits and review points

| Commit/PR | Contents | Review gate |
| --- | --- | --- |
| `chore: initialize macremote monorepo` | README, ignore rules, directories, tool versions. | One root Git repository; no secrets. |
| `chore: add macOS Xcode app` | Xcode project, status view, shared scheme. | Opens/builds/runs on the Mac. |
| `chore: add web and signaling skeletons` | Local page, health endpoint, protocol envelope. | Clean-clone commands work. |
| `docs: define phase zero architecture` | Test matrix, ADR, threat model, cost notes. | Decisions and unknowns are explicit. |
| `ci: add foundation checks` | Web/Node checks and controlled Mac build workflow. | Passing checks within usage limit. |
| `spike: prove capture and browser playback` | Minimal experiments and measurements. | Actual phone shows video or blocker ADR approved for redesign. |

Small commits make it easy to revert a failed WebRTC library or Xcode setting. Keep all changes in the same GitHub repository.

## 5. Final Phase 0 handoff checklist

Run this review from a **fresh clone**, not only the original working folder:

1. Clone the private GitHub repo and verify the expected tree, including `MacRemote.xcodeproj`.
2. Open the project in Xcode; select the shared scheme; build and launch on the Mac.
3. Run the phone-web and signaling start commands and check their local placeholder/health output.
4. Run the documented local checks; inspect CI status and Actions usage.
5. Confirm the capture/encode/WebRTC/input spike reports include the real hardware and measured results.
6. Check `.gitignore`, `git status`, and a repository secret scan. Confirm no personal captures, keys, tokens, `.env`, build output, or nested Git repo reached GitHub.
7. Close Phase 0 issues only when each acceptance criterion in §2 is evidenced. Then start Phase 1's durable local video stream.

## 6. Phase 0 dependencies and fallback decisions

- **Xcode project cannot build from a clean clone:** fix project references, shared schemes, toolchain pinning, or signing settings before any streaming work.
- **Screen capture permission cannot be granted:** verify target/bundle identity and OS settings; document the exact recovery flow before advancing.
- **No suitable native WebRTC binding:** choose and document a maintained alternative or bridge. Do not commit to a long-lived architecture based only on package availability.
- **Private GitHub macOS CI exceeds the ₹0 budget:** keep local Mac builds as the required gate and run hosted macOS CI manually or less often.
- **Target phone browser has playback limitations:** record them in the compatibility matrix and choose the first supported browser explicitly; reconsider the PWA/native-client boundary only with evidence.

**Result of this phase:** the MacRemote Xcode app, web client, signaling service, plans, and checks all live in one private GitHub repository, and the next phase starts from a proven Mac-to-phone technical path.
