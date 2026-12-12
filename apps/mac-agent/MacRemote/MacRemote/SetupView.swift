import AppKit
import SwiftUI

/// First-run setup: what MacRemote does, the two permissions, the relay address, pairing, and Open at Login.
/// Each step checks its own state live, so the owner sees a permission turn green as soon as it's granted.
struct SetupView: View {
    @Bindable var model: AppModel
    var finish: () -> Void
    @State private var step = Step.welcome
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Int, CaseIterable {
        case welcome, screen, accessibility, relay, pair, done
        var title: String {
            switch self {
            case .welcome: "Welcome"
            case .screen: "Screen Recording"
            case .accessibility: "Control"
            case .relay: "Relay"
            case .pair: "Your iPhone"
            case .done: "Ready"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            progress
            Divider()
            ZStack {
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(32)
                }
                .id(step)
                .transition(stepTransition)
            }
            .clipped()
            Divider()
            footer
        }
        .frame(width: 600, height: 560)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: .macRemoteTestStep)) { note in
            if AppSettings.testMode, let index = note.object as? Int, let next = Step(rawValue: index) { go(to: next) }
        }
    }

    /// Steps slide in the direction you're going; with Reduce Motion they only fade.
    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func go(to next: Step) {
        forward = next.rawValue > step.rawValue
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)) { step = next }
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.self) { item in
                VStack(spacing: 6) {
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(height: 4)
                    Text(item.title)
                        .font(.caption)
                        .foregroundStyle(item == step ? .primary : .secondary)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count): \(step.title)")
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .screen: screen
        case .accessibility: accessibility
        case .relay: relay
        case .pair: pair
        case .done: done
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(nsImage: AppModel.appIcon).resizable().frame(width: 84, height: 84)
            Text("Use this Mac from your iPhone").font(.largeTitle.weight(.semibold))
            Text("See the screen, click and type, and move files, from home or anywhere with a connection.")
                .font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                point("lock.shield", "Only phones you pair and approve can connect.")
                point("arrow.left.arrow.right", "The picture, your input and files go straight between your iPhone and this Mac, encrypted. The relay only introduces them.")
                point("folder", "Phones see files only in folders you choose.")
            }
            .padding(.top, 4)
        }
    }

    private var screen: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Allow Screen Recording", "So your phone can see this Mac's screen. MacRemote captures it only while a paired phone is connected.")
            statusLine(ok: model.screenAccess, good: "Screen Recording is allowed", bad: "Not allowed yet")
            if !model.screenAccess {
                Button("Allow Screen Recording…", action: model.requestScreenAccess).buttonStyle(.borderedProminent)
                Text("In System Settings, turn on MacRemote under Privacy & Security › Screen & System Audio Recording. If it's already on but this still says not allowed, reopen MacRemote.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Reopen MacRemote", action: model.relaunch)
            }
        }
    }

    private var accessibility: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Allow control", "Accessibility lets a phone you allow to control this Mac click, scroll and type. Without it, phones can only view.")
            switch model.accessibility {
            case .missing:
                statusLine(ok: false, good: "", bad: "Not allowed yet")
                Button("Open Accessibility Settings…", action: model.requestAccessibility).buttonStyle(.borderedProminent)
                Text("Turn on MacRemote in the list. You can skip this and allow it later.").font(.callout).foregroundStyle(.secondary)
            case .allowed:
                statusLine(ok: true, good: "Allowed", bad: "")
                Button("Test Control", action: model.testControl).buttonStyle(.borderedProminent)
                Text("The test moves the pointer by one point and back.").font(.callout).foregroundStyle(.secondary)
            case .works:
                statusLine(ok: true, good: "Control works", bad: "")
            case .ignored:
                statusLine(ok: false, good: "", bad: "Allowed, but macOS is ignoring it")
                Text(CapabilityProbe.staleAccessMessage).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Open Accessibility Settings…", action: model.requestAccessibility)
                    Button("Test Again", action: model.testControl)
                }
            }
        }
    }

    private var relay: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Connect to a relay", "A relay introduces your iPhone to this Mac. Paste the address you deployed, or the one you were given. It starts with https://.")
            TextField("https://", text: $model.settings.serverURL)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .onSubmit { Task { await model.checkRelay() } }
            HStack(spacing: 10) {
                Button("Check Address") { Task { await model.checkRelay() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.checkingRelay)
                if model.checkingRelay { ProgressView().controlSize(.small) }
                if let check = model.relayCheck {
                    Label(check.text, systemImage: check.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(check.ok ? Color.green : Color.orange)
                }
            }
        }
    }

    private var pair: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("Pair your iPhone", "On iPhone, open the relay address in Safari, tap Share › Add to Home Screen, then open MacRemote from the Home Screen.")
            if !model.phones.isEmpty {
                statusLine(ok: true, good: "Paired: \(model.phones.map(\.name).joined(separator: ", "))", bad: "")
            }
            if let link = model.pairingLink, let image = AppModel.qrCode(link) {
                HStack(alignment: .top, spacing: 20) {
                    Image(nsImage: image).interpolation(.none).resizable().frame(width: 180, height: 180)
                        .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("Pairing code")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("In the Home Screen app, tap **Scan Pairing Code** and point it at this code. Then approve the phone here.")
                        Text("The code works once, for 5 minutes.").font(.callout).foregroundStyle(.secondary)
                        Button("Cancel", action: model.cancelPairing)
                    }
                }
            } else {
                Button(model.phones.isEmpty ? "Show Pairing Code" : "Pair Another Phone", action: model.pairPhone)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.hasRelay)
                if !model.hasRelay { Text("Add the relay address first.").font(.callout).foregroundStyle(.orange) }
            }
        }
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepTitle("You're set", "MacRemote stays in the menu bar so your iPhone can reach this Mac whenever remote access is on.")
            Toggle("Open MacRemote when you log in", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            if !model.runsFromApplications {
                Text("Move MacRemote to your Applications folder so it can open at login.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Toggle("Keep this Mac awake while remote access is on", isOn: $model.settings.keepAwake)
            Text("A Mac that's asleep can't be reached. Closing a laptop's lid still puts it to sleep.").font(.callout).foregroundStyle(.secondary)
        }
    }

    // MARK: Pieces

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Back") { go(to: Step(rawValue: step.rawValue - 1) ?? .welcome) }
            }
            Spacer()
            if step != .done && step != .welcome {
                Button("Skip") { advance() }.buttonStyle(.borderless)
            }
            Button(step == .done ? "Start Using MacRemote" : step == .welcome ? "Get Started" : "Continue") { advance() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    private func advance() {
        if step == .relay, model.settings.server != nil, !model.hasRelay { model.applyServer() }
        if step == .done {
            model.settings.finishedSetup = true
            finish()
            return
        }
        go(to: Step(rawValue: step.rawValue + 1) ?? .done)
    }

    private func stepTitle(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.weight(.semibold))
            Text(detail).font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }

    private func statusLine(ok: Bool, good: String, bad: String) -> some View {
        Label(ok ? good : bad, systemImage: ok ? "checkmark.circle.fill" : "circle.dashed")
            .font(.headline)
            .foregroundStyle(ok ? Color.green : Color.secondary)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24)
        }
        .font(.body)
    }
}
