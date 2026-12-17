import Foundation
import Observation

/// The owner's choices, kept in UserDefaults. Test mode keeps its own copy so tests never change real settings.
@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()
    static let testMode = ProcessInfo.processInfo.environment["MACREMOTE_SHARE_TEST"] == "1"
    static let idleChoices = [10, 30, 60, 120]

    @ObservationIgnored private let defaults: UserDefaults

    /// Turn remote access on when MacRemote opens.
    var startRemoteAccessAtLaunch: Bool { didSet { defaults.set(startRemoteAccessAtLaunch, forKey: "StartRemoteAccessAtLaunch") } }
    /// Closing the window leaves MacRemote running in the menu bar.
    var keepRunningInMenuBar: Bool { didSet { defaults.set(keepRunningInMenuBar, forKey: "KeepRunningInMenuBar") } }
    /// Stop the Mac from sleeping on its own while remote access is on.
    var keepAwake: Bool { didSet { defaults.set(keepAwake, forKey: "KeepAwake") } }
    /// End a session after this many minutes without use.
    var idleMinutes: Int { didSet { defaults.set(idleMinutes, forKey: "IdleMinutes") } }
    /// Look for a new version once a day. Off until the owner turns it on, since it contacts GitHub.
    var checkForUpdates: Bool { didSet { defaults.set(checkForUpdates, forKey: "CheckForUpdates") } }
    /// The relay's address, from the owner's own Cloudflare deployment.
    var serverURL: String { didSet { defaults.set(serverURL, forKey: "ServerURL") } }
    /// The first-run setup was finished or skipped.
    var finishedSetup: Bool { didSet { defaults.set(finishedSetup, forKey: "FinishedSetup") } }

    private init() {
        defaults = Self.testMode ? UserDefaults(suiteName: "com.yugkhandelwal.MacRemote.test") ?? .standard : .standard
        defaults.register(defaults: [
            "StartRemoteAccessAtLaunch": true, "KeepRunningInMenuBar": true, "KeepAwake": true, "IdleMinutes": 30
        ])
        startRemoteAccessAtLaunch = defaults.bool(forKey: "StartRemoteAccessAtLaunch")
        keepRunningInMenuBar = defaults.bool(forKey: "KeepRunningInMenuBar")
        keepAwake = defaults.bool(forKey: "KeepAwake")
        checkForUpdates = defaults.bool(forKey: "CheckForUpdates")
        idleMinutes = Self.idleChoices.contains(defaults.integer(forKey: "IdleMinutes")) ? defaults.integer(forKey: "IdleMinutes") : 30
        serverURL = ProcessInfo.processInfo.environment["MACREMOTE_SERVER"] ?? UserDefaults.standard.string(forKey: "ServerURL") ?? ""
        if Self.testMode {
            // Test mode skips setup unless MACREMOTE_SETUP=1 asks to see it.
            finishedSetup = ProcessInfo.processInfo.environment["MACREMOTE_SETUP"] != "1"
        } else {
            // Copies set up before setup existed already have a relay address: don't make them repeat it.
            finishedSetup = defaults.bool(forKey: "FinishedSetup") || defaults.string(forKey: "ServerURL")?.isEmpty == false
        }
    }

    /// The relay address as a URL, if it looks usable.
    var server: URL? {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme, ["https", "http"].contains(scheme), url.host != nil else { return nil }
        return url
    }
}
