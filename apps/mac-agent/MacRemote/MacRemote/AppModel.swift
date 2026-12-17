import AppKit
import CoreImage.CIFilterBuiltins
import Observation
import ServiceManagement

/// Everything the windows and menu bar show, kept in step with `RemoteController`.
@MainActor
@Observable
final class AppModel {
    enum AccessState: Equatable {
        case missing
        /// Allowed in System Settings; not tested yet.
        case allowed
        case works
        /// Listed as allowed, but macOS drops MacRemote's events (an entry made for an earlier build).
        case ignored
    }

    @ObservationIgnored var settings = AppSettings.shared
    private(set) var remote: RemoteController?
    private(set) var startupError: String?
    private(set) var state = RemoteController.State.off
    private(set) var status = ""
    /// Why the relay can't be reached, while remote access is on and it keeps failing.
    private(set) var relayProblem: String?
    /// The newest things in the activity log that a person would want to see, newest first.
    private(set) var recent: [ActivityLog.Event] = []
    private(set) var pairingLink: String?
    private(set) var pairingExpires: Date?
    private(set) var session: RemoteController.SessionSummary?
    private(set) var phones: [PairedPhone] = []
    private(set) var folders: [SharedFolder] = []
    private(set) var screenAccess = false
    private(set) var accessibility = AccessState.missing
    private(set) var launchAtLogin = false
    private(set) var relayCheck: (ok: Bool, text: String)?
    private(set) var checkingRelay = false

    /// The phone this Mac is watching its screen for, if any.
    private(set) var watch: Watcher.Watch?

    /// Set by the app delegate: asks the owner to approve a phone.
    @ObservationIgnored var approvePairing: (_ name: String, _ code: String) async -> Bool? = { _, _ in nil }

    init() {
        if let server = settings.server {
            start(server: server)
        }
        refreshPermissions()
        refreshLoginItem()
    }

    private func start(server: URL) {
        do {
            let remote = try RemoteController(server: server, testMode: AppSettings.testMode)
            self.remote = remote
            remote.onStatus = { [weak self] message in
                self?.status = message
                print(message)
            }
            remote.onState = { [weak self] state in self?.state = state }
            remote.onPairingLink = { [weak self] link in
                self?.pairingLink = link
                self?.pairingExpires = link == nil ? nil : Date().addingTimeInterval(300)
            }
            remote.onSession = { [weak self] summary in self?.session = summary }
            remote.onWatch = { [weak self] watch in self?.watch = watch }
            remote.onRelayProblem = { [weak self] problem in self?.relayProblem = problem }
            remote.log.onRecord = { [weak self] in Task { @MainActor in self?.reloadRecent() } }
            reloadRecent()
            remote.onListsChanged = { [weak self] in self?.reloadLists() }
            remote.approvePairing = { [weak self] name, code in await self?.approvePairing(name, code) ?? nil }
            reloadLists()
        } catch {
            startupError = "Could not load this Mac's identity: \(error.localizedDescription)"
        }
    }

    // MARK: Remote access

    var hasRelay: Bool { remote != nil }
    var isOn: Bool { remote?.isOn ?? false }

    func setRemoteAccess(_ on: Bool) {
        guard let remote else { return }
        if on { remote.turnOn() } else { remote.turnOff() }
        state = remote.state
    }

    func pairPhone() {
        if !isOn { setRemoteAccess(true) }
        remote?.startPairing()
    }

    func cancelPairing() { remote?.cancelPairing() }
    func disconnect() { remote?.endSession(reason: "Disconnected", phoneReason: .stopped) }
    func retryRelay() { remote?.reconnectNow() }
    private func reloadRecent() { recent = remote?.log.recent(6) ?? [] }

    func renamePhone(_ phone: PairedPhone, to name: String) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do { try remote?.updatePhone(id: phone.id, name: name) } catch { status = "Couldn't rename the phone: \(error.localizedDescription)" }
    }

    func setControl(_ phone: PairedPhone, _ control: Bool) {
        do {
            try remote?.updatePhone(id: phone.id, control: control)
            status = control ? "\(phone.name) can now control this Mac" : "\(phone.name) can now only view this Mac"
        } catch {
            status = "Couldn't change access: \(error.localizedDescription)"
        }
    }

    func removePhone(_ phone: PairedPhone) {
        remote?.removePhone(id: phone.id)
        status = "Removed \(phone.name). It can't connect until you pair it again."
    }

    // MARK: Folders

    func shareFolder(_ url: URL) {
        guard let remote else { return }
        do {
            let folder = try remote.folders.add(url)
            remote.log.record("Shared the folder \(folder.path)")
            status = "Sharing “\(folder.name)” with phones that can control this Mac"
        } catch {
            status = error.localizedDescription
        }
        reloadLists()
    }

    func shareWholeMac() {
        guard let remote else { return }
        do {
            try remote.folders.addWholeMac()
            remote.log.record("Shared the whole Mac")
            status = "The whole Mac is shared with phones that can control it"
        } catch {
            status = error.localizedDescription
        }
        reloadLists()
    }

    func stopSharing(_ folder: SharedFolder) {
        guard let remote else { return }
        try? remote.folders.remove(id: folder.id)
        remote.log.record(folder.isWholeMac ? "Stopped sharing the whole Mac" : "Stopped sharing the folder \(folder.path)")
        status = folder.isWholeMac ? "The whole Mac is no longer shared" : "Stopped sharing “\(folder.name)”"
        reloadLists()
    }

    var sharesWholeMac: Bool { folders.contains(where: \.isWholeMac) }

    private func reloadLists() {
        phones = remote?.phones.phones ?? []
        folders = remote?.folders.all ?? []
    }

    // MARK: Permissions

    func refreshPermissions() {
        // Test mode only: MACREMOTE_PERMISSIONS=granted shows both permissions as allowed, for screenshots of a set-up Mac.
        if AppSettings.testMode, ProcessInfo.processInfo.environment["MACREMOTE_PERMISSIONS"] == "granted" {
            screenAccess = true
            accessibility = .works
            return
        }
        screenAccess = CGPreflightScreenCaptureAccess()
        let trusted = AXIsProcessTrusted()
        if !trusted {
            accessibility = .missing
        } else if accessibility == .missing {
            accessibility = .allowed
        }
    }

    func requestScreenAccess() {
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        refreshPermissions()
    }

    func requestAccessibility() {
        if !CapabilityProbe.checkAccessibility() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        refreshPermissions()
    }

    /// Moves the pointer one point and back to see whether control really works.
    func testControl() {
        refreshPermissions()
        guard accessibility != .missing else { return }
        accessibility = CapabilityProbe.controlWorks() ? .works : .ignored
    }

    /// Quits and reopens MacRemote; macOS applies a new Screen Recording permission only after a relaunch.
    func relaunch() {
        let path = Bundle.main.bundleURL.path
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApplication.shared.terminate(nil)
    }

    // MARK: Updates

    enum UpdateState: Equatable {
        case idle, checking, current
        case available(Updater.Release)
        case installing(Updater.Release)
        /// In place; takes over when MacRemote reopens.
        case installed(String)
        case failed(String)
    }
    private(set) var update = UpdateState.idle

    func checkForUpdate(quietly: Bool = false) async {
        switch update {
        case .checking, .installing, .installed: return
        default: break
        }
        if !quietly { update = .checking }
        do {
            let release = try await Updater().check()
            update = release.map(UpdateState.available) ?? .current
        } catch {
            if !quietly { update = .failed(error.localizedDescription) }
        }
    }

    func installUpdate() async {
        guard case let .available(release) = update else { return }
        update = .installing(release)
        do {
            try await Updater().install(release)
            update = .installed(release.version)
            remote?.log.record("Installed MacRemote \(release.version); it starts when MacRemote reopens")
        } catch {
            update = .failed(error.localizedDescription)
        }
    }

    /// Checks at launch and then daily, while the owner wants that.
    func watchForUpdates() async {
        while !Task.isCancelled {
            if settings.checkForUpdates { await checkForUpdate(quietly: true) }
            try? await Task.sleep(for: .seconds(24 * 3600))
        }
    }

    // MARK: Login item

    func refreshLoginItem() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            status = "Couldn't change Open at Login: \(error.localizedDescription)"
        }
        refreshLoginItem()
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    /// True when running from a build folder rather than Applications, where Open at Login is fragile.
    var runsFromApplications: Bool { Bundle.main.bundleURL.path.hasPrefix("/Applications/") }

    // MARK: Relay

    func applyServer() {
        guard let url = settings.server else {
            relayCheck = (false, "Enter the relay's https:// address")
            return
        }
        if let remote { remote.setServer(url) } else { start(server: url) }
    }

    func checkRelay() async {
        guard let url = settings.server else {
            relayCheck = (false, "Enter the relay's https:// address")
            return
        }
        checkingRelay = true
        defer { checkingRelay = false }
        var request = URLRequest(url: url.appending(path: "version"), timeoutInterval: 6)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["version"] != nil else {
                relayCheck = (false, "That address answered, but it isn't a MacRemote relay")
                return
            }
            relayCheck = (true, "Relay reachable")
            applyServer()
        } catch {
            relayCheck = (false, "Couldn't reach it: \(error.localizedDescription)")
        }
    }

    // MARK: Helpers

    var logFile: URL? { remote?.log.file }

    func openLog() {
        guard let remote else { return }
        if !FileManager.default.fileExists(atPath: remote.log.file.path) { remote.log.record("Activity log opened") }
        NSWorkspace.shared.open(remote.log.file)
    }

    /// The app's own icon, read from the bundle so it shows even before the Finder's icon cache knows the app.
    static let appIcon: NSImage = NSImage(named: "AppIcon") ?? NSApplication.shared.applicationIconImage

    /// The last pairing code drawn, so redraws (the countdown ticks every second) reuse one bitmap.
    private static var qrCache: (text: String, image: NSImage)?

    /// Renders the QR code once into a plain bitmap. A Core Image-backed image would be re-rendered on every redraw.
    static func qrCode(_ text: String) -> NSImage? {
        if let qrCache, qrCache.text == text { return qrCache.image }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let bitmap = CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: output.extent) else { return nil }
        let image = NSImage(cgImage: bitmap, size: output.extent.size)
        qrCache = (text, image)
        return image
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
}
