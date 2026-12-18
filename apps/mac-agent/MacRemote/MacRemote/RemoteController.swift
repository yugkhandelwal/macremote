import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import Network
import ScreenCaptureKit
import WebRTC

/// Keeps this Mac reachable through the relay, pairs phones, and runs one signed session at a time.
@MainActor
final class RemoteController {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    struct PairingRequest { let name: String }

    /// What the window shows about the current session.
    struct SessionSummary: Equatable {
        let phoneId: String
        var phoneName: String
        var control: Bool
        let started: Date
        var showing: String
        var route: String?
        var waitingForAccess: Bool
    }

    var onStatus: (String) -> Void = { _ in }
    var onState: (State) -> Void = { _ in }
    /// Shows a pairing link, or nil to hide it.
    var onPairingLink: (String?) -> Void = { _ in }
    /// Asks the owner whether to pair this phone, showing its name and the code on its screen.
    /// Returns nil to refuse, or whether to allow control.
    var approvePairing: (_ name: String, _ code: String) async -> Bool? = { _, _ in nil }
    /// The current session's details, or nil when no phone is connected.
    var onSession: (SessionSummary?) -> Void = { _ in }
    /// The paired phones or shared folders changed.
    var onListsChanged: () -> Void = {}
    /// Why the relay can't be reached, or nil once it answers.
    var onRelayProblem: (String?) -> Void = { _ in }
    /// Something about watching the screen for a phone changed.
    var onWatch: (Watcher.Watch?) -> Void = { _ in }

    /// Why a session ended, as the phone is told. The phone stays disconnected only when a person chose that
    /// or the session went unused; for anything else it reconnects by itself.
    enum EndReason: String {
        case stopped, off, idle, removed
        case lost, access, replaced
        case noDisplay = "no-display"
    }

    enum State: Equatable { case off, connecting, ready, inSession(String) }

    let phones = PairedPhones()
    let folders = SharedFolders(file: Storage.folder.appending(path: "shared-folders.json"))
    let log = ActivityLog(file: Storage.folder.appending(path: "activity.log"))
    /// A session ends after this long without any input or file activity from the phone.
    private var idleLimit: TimeInterval {
        ProcessInfo.processInfo.environment["MACREMOTE_IDLE_SECONDS"].flatMap(Double.init) ?? Double(AppSettings.shared.idleMinutes * 60)
    }
    private var sleepAssertion: IOPMAssertionID = 0
    private var wakeObserver: NSObjectProtocol?
    private let pathMonitor = NWPathMonitor()
    private var reconnectSoon = false
    private let identity: MacIdentity
    private(set) var server: URL
    private let testMode: Bool
    private let soundInput = SoundInput()
    private lazy var factory = RTCPeerConnectionFactory(encoderFactory: SharpEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory(),
                                                        audioDevice: soundInput)
    private var loop: Task<Void, Never>?
    private var relay: RelayClient?
    private var pairing: (secret: Data, expires: Date)?
    /// The pairing question on screen, and the phone connection it is for. Closed if that phone leaves.
    private var pendingApproval: (cid: String, task: Task<Bool?, Never>)?
    /// Hello nonces seen recently, so a recorded hello can't be sent again.
    private var recentHellos: [String: Date] = [:]
    /// TURN servers from the relay, if its owner set them up. Shared with the phone in the signed offer.
    private var iceServers: [[String: Any]] = []
    private var session: Session?
    private var lastCPU = (time: Date(), seconds: 0.0)
    private var lastEncode = (frames: 0, seconds: 0.0)
    private(set) var state = State.off { didSet { onState(state) } }

    private let parked = ParkedUploads()
    private let curtain: Curtain
    private let phoneDisplay: PhoneDisplay
    /// Runs out a short while after a lost connection, then takes the phone's display away.
    private var phoneDisplayTask: Task<Void, Never>?
    private let actions: MacActions
    private let watcher = Watcher()
    /// Runs out a short while after a lost connection, then locks the Mac and lifts the curtain.
    private var curtainTask: Task<Void, Never>?

    init(server: URL, testMode: Bool) throws {
        curtain = Curtain(testMode: testMode)
        phoneDisplay = PhoneDisplay(testMode: testMode)
        actions = MacActions(testMode: testMode)
        identity = try MacIdentity.loadOrCreate()
        if identity.isNew { log.record("Moved this Mac's key into the Secure Enclave. Phones paired before must pair again.") }
        self.server = server
        self.testMode = testMode
        // After sleep the relay connection is usually dead; reconnect at once instead of waiting for a retry.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.reconnectNow() }
        }
        // Switching Wi-Fi networks leaves the old relay socket looking open on this side, while the relay keeps
        // forwarding phones to it and nothing arrives. Reconnect whenever the network route changes.
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let route = path.status == .satisfied
                ? path.availableInterfaces.map(\.name).joined(separator: ",") + (path.supportsIPv4 ? "+4" : "") + (path.supportsIPv6 ? "+6" : "")
                : nil
            Task { @MainActor in self?.networkRouteChanged(to: route) }
        }
        pathMonitor.start(queue: .main)
    }

    /// Changes the relay address, reconnecting if remote access is on.
    func setServer(_ url: URL) {
        guard url != server else { return }
        let wasOn = isOn
        if wasOn { turnOff() }
        server = url
        if wasOn { turnOn() }
    }

    /// The last network route seen, or nil while offline.
    private var networkRoute: String??

    private func networkRouteChanged(to route: String?) {
        defer { networkRoute = route }
        // The first report is the network at launch; only later changes call for a new connection.
        guard let previous = networkRoute, previous != route, route != nil else { return }
        reconnectNow()
    }

    /// Drops the relay connection so the loop reconnects straight away.
    func reconnectNow() {
        guard isOn else { return }
        reconnectSoon = true
        relay?.close()
    }

    /// Keeps the Mac from idle-sleeping while remote access is on, if the owner wants that.
    func updateSleepAssertion() {
        let want = isOn && AppSettings.shared.keepAwake
        if want, sleepAssertion == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                        "MacRemote: remote access is on" as CFString, &sleepAssertion)
        } else if !want, sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
    }

    var isOn: Bool { loop != nil }

    // MARK: Relay connection

    func turnOn() {
        guard loop == nil else { return }
        state = .connecting
        updateSleepAssertion()
        loop = Task {
            var delay = 1.0
            while !Task.isCancelled {
                do {
                    try await serveRelay()
                    delay = 1
                } catch is CancellationError {
                    break
                } catch {
                    if Task.isCancelled { break }
                    // Reconnecting on purpose (a network change, waking up) isn't a problem to report.
                    if !reconnectSoon {
                        print("Can't reach the relay. Retrying… (\(error.localizedDescription))")
                        onRelayProblem(error.localizedDescription)
                    }
                }
                state = .connecting
                if reconnectSoon {
                    reconnectSoon = false
                    delay = 1
                }
                // Wait in short steps, so Try Now, waking up or a new network cuts a long wait short.
                let until = Date().addingTimeInterval(delay)
                delay = min(delay * 2, 30)
                while Date() < until, !reconnectSoon, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                }
                if reconnectSoon {
                    reconnectSoon = false
                    delay = 1
                }
            }
        }
    }

    func turnOff() {
        loop?.cancel()
        loop = nil
        stopWatching()
        endSession(reason: "Remote access turned off", phoneReason: .off)
        if curtain.isDown { lockAndLift() }
        phoneDisplay.hide()
        onRelayProblem(nil)
        relay?.close()
        relay = nil
        cancelPairing()
        state = .off
        updateSleepAssertion()
        onStatus("Remote access is off")
    }

    private func serveRelay() async throws {
        var components = URLComponents(url: server, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = "/ws/mac/\(identity.macId)"
        let relay = RelayClient(url: components.url!)
        self.relay = relay
        defer {
            relay.close()
            if self.relay === relay { self.relay = nil }
        }
        let keepAlive = Task {
            var ticks = 0
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(25))
                // The relay answers every ping. Silence means the socket is dead even though it hasn't
                // reported an error, so close it: that ends the receive below and the loop reconnects.
                guard Date().timeIntervalSince(relay.lastHeard) < 60 else {
                    relay.close()
                    return
                }
                do {
                    try await relay.send(["t": "ping"])
                } catch {
                    relay.close()
                    return
                }
                // TURN credentials last two days; ask for fresh ones every six hours.
                ticks += 1
                if ticks % 864 == 0 { try await relay.send(["t": "ice"]) }
            }
        }
        defer { keepAlive.cancel() }
        while true {
            try Task.checkCancellation()
            let message = try await relay.receive()
            switch message["t"] as? String {
            case "challenge":
                guard let nonce = message["nonce"] as? String else { throw Failure("Bad challenge") }
                try await relay.send([
                    "t": "auth", "pub": identity.publicKey, "sig": try identity.sign(Signed.room(identity.macId, nonce))
                ])
            case "ready":
                iceServers = (message["ice"] as? [[String: Any]]) ?? []
                state = .ready
                onRelayProblem(nil)
                onStatus(identity.isNew && phones.phones.isEmpty
                    ? "This Mac's key is now kept in its Secure Enclave. Click Pair a Phone and scan the code again with your phone."
                    : phones.phones.isEmpty ? "Ready. Click Pair a Phone to add your phone." : "Ready for your phone")
                if testMode { startPairing() }
            case "ice":
                iceServers = (message["ice"] as? [[String: Any]]) ?? iceServers
            case "from":
                if let cid = message["cid"] as? String, let body = message["m"] as? [String: Any] {
                    await handle(body, from: cid)
                }
            case "gone":
                if let cid = message["cid"] as? String {
                    session?.phoneLeftRelay(cid)
                    if pendingApproval?.cid == cid { pendingApproval?.task.cancel() }
                }
            default:
                break
            }
        }
    }

    private func reply(_ cid: String, _ message: [String: Any]) async {
        try? await relay?.send(["t": "to", "cid": cid, "m": message])
    }

    private func handle(_ message: [String: Any], from cid: String) async {
        switch message["t"] as? String {
        case "pair-request":
            // The owner may take a while to answer. Keep reading the relay meanwhile, or its pongs go
            // unread and the keep-alive would close the connection the answer has to go back on.
            Task { await handlePairing(message, from: cid) }
        case "hello":
            await handleHello(message, from: cid)
        case "answer":
            session?.receiveAnswer(message, from: cid)
        case "stats":
            if let session, session.cid == cid {
                session.phoneInput = ["inputSent", "inputSkipped", "inputChannel"].compactMap { key in message[key].map { "\(key)=\($0)" } }
                    .joined(separator: " ")
                let keys = ["fps", "width", "height", "decoded", "dropped", "lost", "kbps", "rttMs", "bufferMs", "decodeMs", "processMs", "route", "soundMs", "soundLost", "soundFilled"]
                session.delays.add(message)
                print("phone " + keys.compactMap { key in message[key].map { "\(key)=\($0)" } }.joined(separator: " "))
            }
        case "bye":
            if session?.cid == cid { endSession(reason: "Your phone disconnected", phoneReason: .stopped) }
        default:
            break
        }
    }

    // MARK: Pairing

    func startPairing() {
        let secret = Data.random(16)
        pairing = (secret, Date().addingTimeInterval(300))
        let link = "\(server.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/#pair=\(identity.macId).\(secret.base64url)"
        onPairingLink(link)
        if testMode { print("pairing link \(link)") }
        onStatus("Scan the code with your phone's camera within 5 minutes")
        Task {
            try? await Task.sleep(for: .seconds(300))
            if let pairing, pairing.secret == secret {
                cancelPairing()
                onStatus("Pairing code expired")
            }
        }
    }

    func cancelPairing() {
        pairing = nil
        onPairingLink(nil)
    }

    private func handlePairing(_ message: [String: Any], from cid: String) async {
        guard let pairing, pairing.expires > Date(),
              let phoneKey = message["pub"] as? String, let raw = Data(base64url: phoneKey), raw.count == 65,
              let proof = message["proof"] as? String,
              DeviceKey.validHMAC(proof, secret: pairing.secret, text: Signed.pairProof(identity.macId, phoneKey)) else {
            await reply(cid, ["t": "pair-denied", "reason": "expired"])
            return
        }
        // One use only, whatever the owner decides.
        cancelPairing()
        let name = DeviceKey.cleanName(message["name"] as? String)
        let code = DeviceKey.pairCode(secret: pairing.secret, macId: identity.macId, phoneKey: phoneKey)
        if testMode { print("pairing code \(code)") }
        // The phone gives up after 3 minutes, and a question left open would block the next pairing,
        // so the question closes when the phone leaves or that time is up.
        let ask = approvePairing
        let question = Task { testMode ? true : await ask(name, code) }
        pendingApproval = (cid, question)
        let deadline = Task { try await Task.sleep(for: .seconds(170)); question.cancel() }
        let answer = await question.value
        deadline.cancel()
        if pendingApproval?.cid == cid { pendingApproval = nil }
        if question.isCancelled {
            log.record("Pairing not answered: \(name) left or waited too long")
            onStatus("Pairing cancelled: the phone stopped waiting. Click Pair a Phone to try again.")
            await reply(cid, ["t": "pair-denied", "reason": "expired"])
            return
        }
        guard let control = answer else {
            log.record("Pairing refused: \(name)")
            onStatus("Pairing refused")
            await reply(cid, ["t": "pair-denied", "reason": "refused"])
            return
        }
        do {
            try phones.add(PairedPhone(id: DeviceKey.id(for: raw), name: name, publicKey: phoneKey, control: control, pairedAt: Date()))
            await reply(cid, [
                "t": "pair-ok", "macPub": identity.publicKey, "sig": try identity.sign(Signed.paired(identity.macId, phoneKey))
            ])
            log.record("Paired \(name) (\(DeviceKey.id(for: raw).prefix(8))) with \(control ? "control" : "view only")")
            onStatus("Paired \(name)")
            onState(state)
            onListsChanged()
        } catch {
            onStatus("Pairing failed: \(error.localizedDescription)")
            await reply(cid, ["t": "pair-denied", "reason": "error"])
        }
    }

    func removePhone(id: String) {
        if session?.phone.id == id { endSession(reason: "Phone removed", phoneReason: .removed) }
        if watcher.current?.phoneId == id { stopWatching() }
        if let phone = phones.phones.first(where: { $0.id == id }) { log.record("Removed \(phone.name) (\(id.prefix(8))); it can no longer connect") }
        try? phones.remove(id: id)
        onState(state)
        onListsChanged()
    }

    /// Renames a phone or changes what it may do. A connected phone whose access changed is sent away and comes
    /// straight back with its new access, so no part of the old session can keep the old rights.
    func updatePhone(id: String, name: String? = nil, control: Bool? = nil) throws {
        guard let old = phones.phones.first(where: { $0.id == id }) else { return }
        var phone = old
        if let name { phone.name = DeviceKey.cleanName(name) }
        if let control { phone.control = control }
        guard phone != old else { return }
        try phones.update(phone)
        if phone.name != old.name { log.record("Renamed \(old.name) (\(id.prefix(8))) to \(phone.name)") }
        if phone.control != old.control {
            log.record("\(phone.name) (\(id.prefix(8))) \(phone.control ? "may now control this Mac" : "is now view only")")
            if session?.phone.id == id { endSession(reason: "Access changed", phoneReason: .access) }
            if !phone.control, watcher.current?.phoneId == id { stopWatching() }
        } else if let session, session.phone.id == id {
            session.phone.name = phone.name
            session.summary?.phoneName = phone.name
            onSession(session.summary)
        }
        onListsChanged()
    }

    // MARK: Sessions

    private func handleHello(_ message: [String: Any], from cid: String) async {
        guard let key = message["pub"] as? String, let phone = phones.phone(withKey: key) else {
            let id = (message["pub"] as? String).flatMap { Data(base64url: $0) }.map { String(DeviceKey.id(for: $0).prefix(8)) } ?? "no key"
            log.record("Refused a phone that isn't paired (\(id))")
            await reply(cid, ["t": "denied", "reason": "not-paired"])
            return
        }
        // The hello must be signed by the paired phone, recent, and not seen before. Otherwise anyone who
        // learned a phone's public key could end its session or make this Mac start capturing.
        let now = Date()
        recentHellos = recentHellos.filter { now.timeIntervalSince($0.value) < 300 }
        guard let phoneNonce = message["nonce"] as? String, phoneNonce.count >= 16, phoneNonce.count <= 64,
              recentHellos[phoneNonce] == nil,
              let time = (message["time"] as? NSNumber)?.int64Value, abs(now.timeIntervalSince1970 - Double(time) / 1000) < 120,
              let signature = message["sig"] as? String,
              DeviceKey.verify(publicKey: key, text: Signed.hello(identity.macId, key, nonce: phoneNonce, time: time), signature: signature) else {
            log.record("Ignored an unsigned or stale hello for \(phone.name)")
            await reply(cid, ["t": "hello-refused", "reason": "signature"])
            return
        }
        recentHellos[phoneNonce] = now
        if let session {
            // The same phone reconnecting replaces its old session; another phone waits.
            guard session.phone.id == phone.id else {
                log.record("Refused \(phone.name): another phone is connected")
                await reply(cid, ["t": "busy"])
                return
            }
            endSession(reason: nil, phoneReason: .replaced)
        }
        let session = Session(phone: phone, cid: cid)
        session.takesSoundTrack = message["sound"] as? String == "track"
        self.session = session
        curtainTask?.cancel()
        phoneDisplayTask?.cancel()
        state = .inSession(phone.name)
        onStatus("\(phone.name) is connecting…")
        session.task = Task {
            do {
                try await run(session, phoneNonce: phoneNonce)
                if self.session === session { endSession(reason: "Lost the connection to \(session.phone.name)") }
            } catch is IdleTimeout {
                let minutes = Int((idleLimit / 60).rounded())
                let span = minutes < 1 ? "\(Int(idleLimit)) seconds" : "\(minutes) minutes"
                if self.session === session { endSession(reason: "Ended \(phone.name)'s session after \(span) without use", phoneReason: .idle) }
            } catch is CancellationError {
            } catch CapabilityProbeError.noDisplay {
                if self.session === session {
                    endSession(reason: "\(phone.name) couldn't connect: this Mac has no display on. Its lid may be closed.", phoneReason: .noDisplay)
                }
            } catch {
                if self.session === session { endSession(reason: "Connection to \(phone.name) failed: \(error.localizedDescription)") }
            }
        }
    }

    func endSession(reason: String?, phoneReason: EndReason = .lost) {
        guard let session else { return }
        self.session = nil
        session.task?.cancel()
        session.cleanUp()
        let cid = session.cid
        let minutes = Int(Date().timeIntervalSince(session.started) / 60)
        log.record("Session ended: \(session.phone.name), \(minutes) min. \(reason ?? "Replaced by a new connection from the same phone")")
        log.record("Input check: phone \(session.phoneInput.isEmpty ? "sent no stats" : session.phoneInput); Mac received \(session.link.received), applied \(session.link.applied)")
        if let line = session.delays.line { log.record("Delay check: \(line)") }
        var ended: [String: Any] = ["t": "ended", "reason": phoneReason.rawValue]
        if phoneReason == .idle { ended["minutes"] = max(1, Int((idleLimit / 60).rounded())) }
        Task { await reply(cid, ended) }
        if state != .off { state = relay == nil ? .connecting : .ready }
        onSession(nil)
        if let reason { onStatus(reason) }
        // The phone usually comes back after a lost connection; keep its display and the curtain as they are meanwhile.
        let comesBack = [.lost, .access, .replaced, .noDisplay].contains(phoneReason)
        phoneDisplayTask?.cancel()
        if !comesBack {
            phoneDisplay.hide()
        } else if phoneDisplay.isOn {
            phoneDisplayTask = Task {
                try? await Task.sleep(for: .seconds(phoneDisplayGrace))
                if !Task.isCancelled, self.session == nil { phoneDisplay.hide() }
            }
        }
        guard curtain.isDown else { return }
        if comesBack {
            curtainTask?.cancel()
            curtainTask = Task {
                try? await Task.sleep(for: .seconds(curtainGrace))
                if !Task.isCancelled, self.session == nil { lockAndLift() }
            }
        } else {
            lockAndLift()
        }
    }

    // MARK: Privacy Curtain

    /// How long the screen stays covered for a phone that lost its connection, before the Mac locks.
    private var curtainGrace: Double { testMode ? 4 : 120 }

    /// Locks first, so lifting the curtain never shows what was open to whoever is at the Mac.
    private func lockAndLift() {
        Task {
            let locked = await lockMac()
            curtain.lift()
            log.record(locked ? "Locked the Mac and lifted the privacy curtain" : "Lifted the privacy curtain, but couldn't lock the Mac")
            if !locked { onStatus("The privacy curtain is off, but macOS didn't lock this Mac") }
        }
    }

    private func lockMac() async -> Bool {
        if testMode {
            print("lock")
            return true
        }
        return await ScreenLock.lock()
    }

    /// Quitting takes the curtain with it, so lock first.
    func prepareToQuit() {
        if curtain.isDown, !testMode { ScreenLock.request() }
        parked.discardAll()
    }

    /// One of MacRemote's private windows opened: take it out of the picture.
    func refreshPicture() {
        guard let source = session?.source else { return }
        Task { try? await source.refresh() }
    }

    private func setCurtain(_ down: Bool, session: Session) async throws {
        if down {
            curtain.exclude = { [weak session] in try await session?.source?.refresh() }
            try await curtain.lower(phone: session.phone.name)
            log.record("\(session.phone.name) covered this Mac's displays with the privacy curtain")
        } else if curtain.isDown {
            curtain.lift()
            log.record("\(session.phone.name) lifted the privacy curtain")
        }
    }

    // MARK: The phone as a display

    /// How long the display stays for a phone that lost its connection, so its windows aren't moved about for nothing.
    private var phoneDisplayGrace: Double { testMode ? 4 : 30 }

    /// `on` adds or removes the display. Without it, a size gives the display that's there a new shape.
    private func handleExtend(_ message: [String: Any], session: Session) async throws -> [String: Any] {
        let on = message["on"] as? Bool
        if on == false {
            if phoneDisplay.isOn {
                if session.source?.target == phoneDisplay.target { try await show(.mainDisplay, session: session) }
                phoneDisplay.hide()
                log.record("\(session.phone.name) stopped being a display of this Mac")
            }
        } else if let width = (message["w"] as? NSNumber)?.doubleValue, let height = (message["h"] as? NSNumber)?.doubleValue,
                  on == true || phoneDisplay.belongs(to: session.phone) {
            let wasOn = phoneDisplay.belongs(to: session.phone)
            let target = try await phoneDisplay.show(width: width, height: height, phone: session.phone)
            // The phone may have left while macOS was adding the display.
            guard self.session === session else {
                if self.session == nil { phoneDisplay.hide() }
                throw Failure("Connection lost")
            }
            do {
                try await show(target, session: session)
            } catch {
                phoneDisplay.hide()
                throw error
            }
            if !wasOn { log.record("\(session.phone.name) became a display of this Mac") }
        }
        guard phoneDisplay.belongs(to: session.phone) else { return ["on": false] }
        return ["on": true, "w": phoneDisplay.size.width, "h": phoneDisplay.size.height]
    }

    private func show(_ target: CaptureTarget, session: Session) async throws {
        guard let source = session.source else { throw Failure("Connection lost") }
        session.summary?.showing = try await source.select(target)
        if self.session === session { onSession(session.summary) }
    }

    // MARK: Tell Me When

    func stopWatching() {
        guard let watch = watcher.current else { return }
        watcher.stop()
        onWatch(nil)
        log.record("Stopped watching the screen for \(watch.phoneName)")
    }

    private func startWatching(_ message: [String: Any], session: Session) throws {
        func part(_ key: String) -> Double { min(1, max(0, (message[key] as? NSNumber)?.doubleValue ?? 0)) }
        let area = CGRect(x: part("x"), y: part("y"), width: min(part("w"), 1 - part("x")), height: min(part("h"), 1 - part("y")))
        guard area.width >= 0.005, area.height >= 0.005, let goal = (message["goal"] as? String).flatMap(WatchJudge.Goal.init) else {
            throw Failure("Choose a larger part of the screen.")
        }
        let target = session.source?.target ?? .mainDisplay
        let push = PushTarget(message["push"] as? [String: Any])
        let phone = session.phone
        let testPicture = testMode ? ProcessInfo.processInfo.environment["MACREMOTE_SNAPSHOT"].map { URL(filePath: $0).appending(path: "watch") } : nil
        let testMode = testMode
        let watch = Watcher.Watch(phoneId: phone.id, phoneName: phone.name, goal: goal)
        watcher.start(watch, grab: {
            if testMode { return testPicture.flatMap { try? Data(contentsOf: $0) }.map([UInt8].init) ?? [0] }
            return try await Watcher.grab(target, area: area)
        }, done: { [weak self] outcome in self?.watchEnded(watch, outcome, push: push) })
        onWatch(watch)
        log.record("Watching part of the screen for \(phone.name), until it \(goal == .change ? "changes" : "stops changing")")
    }

    private func watchEnded(_ watch: Watcher.Watch, _ outcome: Watcher.Outcome, push: PushTarget?) {
        onWatch(nil)
        // Nothing of what's on the screen goes in the message: it shows on a locked phone.
        let (title, body): (String, String) = switch (outcome, watch.goal) {
        case (.happened, .change): ("Your Mac’s screen changed", "The part you were watching looks different now.")
        case (.happened, .still): ("Your Mac looks finished", "The part you were watching has stopped changing.")
        case (.closed, _): ("The window closed", "The window you were watching on your Mac is gone.")
        case (.tooLong, _): ("Stopped watching your Mac", "Nothing happened in 12 hours.")
        }
        log.record("Told \(watch.phoneName): \(title)")
        if let session, session.phone.id == watch.phoneId { session.link.notify(["t": "watched", "title": title, "body": body]) }
        guard let push else { return }
        if testMode { return print("push \(push.endpoint.host ?? ""): \(title)") }
        let contact = server.absoluteString
        Task { if !(await push.send(title: title, body: body, contact: contact)) { log.record("The notification to \(watch.phoneName) couldn't be sent") } }
    }

    private func run(_ session: Session, phoneNonce: String) async throws {
        let source: FrameSource
        // A phone that was a display a moment ago still is. Otherwise the display has no phone to show it.
        let extended = session.phone.control && phoneDisplay.belongs(to: session.phone) ? phoneDisplay.target : nil
        if extended == nil { phoneDisplay.hide() }
        if testMode {
            let synthetic = SyntheticSource()
            session.frame.current = CGRect(x: 0, y: 0, width: 1512, height: 982)
            session.link.onInput = { synthetic.toggleMarker() }
            session.link.fakeClipboard = "Text from the test Mac"
            if let extended { _ = try await synthetic.select(extended) }
            source = synthetic
        } else {
            source = ScreenSource(target: extended ?? .mainDisplay, frame: session.frame)
        }
        session.summary = SessionSummary(phoneId: session.phone.id, phoneName: session.phone.name, control: false, started: Date(),
                                         showing: extended != nil ? session.phone.name
                                             : testMode ? SyntheticSource.displayName : CaptureSources.displayName(CGMainDisplayID()),
                                         route: nil, waitingForAccess: false)
        source.onTargetChange = { [weak self, weak session] _, name in
            Task { @MainActor in
                guard let self, let session else { return }
                session.summary?.showing = name
                if self.session === session { self.onSession(session.summary) }
                session.link.notify(["t": "source", "name": name, "reason": "closed"])
            }
        }
        session.link.onSourceRequest = { [weak self, weak session] message, reply in
            Task { @MainActor in
                guard let self, let session, self.session === session else { return }
                await self.handleSourceRequest(message, session: session, source: source, reply: reply)
            }
        }
        let videoSource = factory.videoSource(forScreenCast: true)
        let capturer = RTCVideoCapturer(delegate: videoSource)
        source.onFrame = { buffer in
            videoSource.capturer(capturer, didCapture: RTCVideoFrame(
                buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0,
                timeStampNs: Int64(DispatchTime.now().uptimeNanoseconds)
            ))
        }
        source.onStop = { [weak self, weak session] error in
            Task { @MainActor in
                guard let self, let session, self.session === session else { return }
                // Stop Sharing in the macOS menu bar is the owner ending the session; anything else is a fault to recover from.
                let byOwner = (error as? SCStreamError)?.code == .userStopped
                self.endSession(reason: byOwner ? "Screen sharing was stopped on this Mac"
                                    : "Screen capture stopped\(error.map { ": \($0.localizedDescription)" } ?? "")",
                                phoneReason: byOwner ? .stopped : .lost)
            }
        }
        session.source = source
        session.link.onActivity = { [clock = session.clock] in clock.touch() }
        session.link.onPointer = { [weak session] on in
            Task { @MainActor in
                guard let session else { return }
                session.pointerImages = on ? PointerImages(frame: session.frame) { [weak link = session.link] in link?.notify($0) } : nil
                await source.setShowsCursor(!on)
            }
        }
        session.link.onQuality = { [weak session] detail in
            Task { @MainActor in
                session?.sharp = detail != .fast
                session?.sound?.setMono(detail == .fast)
                await source.setDetail(detail)
            }
        }
        session.link.onAsk = { [weak self, weak session] message, reply in
            Task { @MainActor in
                guard let self, let session, self.session === session else { return }
                self.handleAsk(message, session: session, reply: reply)
            }
        }
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        configuration.iceServers = [RTCIceServer(urlStrings: ["stun:stun.cloudflare.com:3478"])] + iceServers.compactMap { server in
            guard let urls = server["urls"] as? [String] ?? (server["urls"] as? String).map({ [$0] }) else { return nil }
            return RTCIceServer(urlStrings: urls, username: server["username"] as? String, credential: server["credential"] as? String)
        }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: session.peerEvents),
              let sender = peer.add(factory.videoTrack(with: videoSource, trackId: "screen"), streamIds: ["macremote"]) else {
            throw Failure("Could not create the video connection")
        }
        session.peer = peer
        // The phone may open one more channel, for pointer positions that aren't worth resending when lost.
        session.peerEvents.onChannel = { [weak self, weak session] channel in
            guard ["pointer", "sound"].contains(channel.label) else { return channel.close() }
            Task { @MainActor in
                guard let self, let session, self.session === session, session.phone.control else { return channel.close() }
                if channel.label == "sound" {
                    session.sound?.stop()
                    let sound = SoundLink(channel: channel, testMode: self.testMode, onProblem: self.soundProblem)
                    sound.setMono(!session.sharp)
                    session.sound = sound
                    session.soundChannel = channel
                    return
                }
                channel.delegate = session.link.pointer
                session.pointerChannel = channel
            }
        }
        // An older page would take the sound for the picture, so only a page that says it knows better gets the track.
        if session.takesSoundTrack, session.phone.control {
            session.soundTrack = SoundTrack(peer: peer, factory: factory, input: soundInput, testMode: testMode, onProblem: soundProblem)
        }
        let channelConfiguration = RTCDataChannelConfiguration()
        channelConfiguration.isOrdered = true
        guard let channel = peer.dataChannel(forLabel: "input", configuration: channelConfiguration) else {
            throw Failure("Could not create the control channel")
        }
        channel.delegate = session.link
        session.channel = channel
        // Files only for phones allowed to control the Mac, and only inside folders the owner shared.
        if session.phone.control {
            let files = FileLink(folders: folders, parked: parked, phoneId: session.phone.id)
            files.onActivity = { [clock = session.clock] in clock.touch() }
            // Each transfer also shows in the window, so the owner sees file activity as it happens.
            files.onEvent = { [log, weak self] event in
                log.record(event)
                Task { @MainActor in self?.onStatus(event) }
            }
            let fileConfiguration = RTCDataChannelConfiguration()
            fileConfiguration.isOrdered = true
            if let fileChannel = peer.dataChannel(forLabel: "files", configuration: fileConfiguration) {
                fileChannel.delegate = files
                session.files = files
                session.fileChannel = fileChannel
            }
        }
        let parameters = sender.parameters
        parameters.degradationPreference = NSNumber(value: RTCDegradationPreference.maintainResolution.rawValue)
        for encoding in parameters.encodings {
            encoding.maxBitrateBps = 20_000_000
            encoding.maxFramerate = NSNumber(value: streamFrameRate)
        }
        sender.parameters = parameters

        try await peer.setLocalDescription(peer.offer(for: constraints))
        try await Self.waitForCandidates(peer)
        guard let offer = peer.localDescription else { throw Failure("No network connection found") }
        let macNonce = Data.random(18).base64url
        var offerMessage: [String: Any] = [
            "t": "offer", "sdp": offer.sdp, "nonce": macNonce,
            "sig": try identity.sign(Signed.offer(identity.macId, phoneNonce: phoneNonce, macNonce: macNonce, sdp: offer.sdp))
        ]
        if !iceServers.isEmpty {
            // Older phone pages read `ice`; newer ones take only `iceText`, covered by `iceSig`.
            offerMessage["ice"] = iceServers
            if let data = try? JSONSerialization.data(withJSONObject: iceServers), let iceText = String(data: data, encoding: .utf8) {
                offerMessage["iceText"] = iceText
                offerMessage["iceSig"] = try identity.sign(
                    Signed.offerWithIce(identity.macId, phoneNonce: phoneNonce, macNonce: macNonce, ice: iceText, sdp: offer.sdp))
            }
        }
        await reply(session.cid, offerMessage)

        let answer = try await session.waitForAnswer(timeout: 30)
        guard let sdp = answer["sdp"] as? String, let signature = answer["sig"] as? String,
              DeviceKey.verify(publicKey: session.phone.publicKey,
                               text: Signed.answer(identity.macId, macNonce: macNonce, phoneNonce: phoneNonce, sdp: sdp),
                               signature: signature) else {
            throw Failure("The phone's answer was not signed by the paired key")
        }
        // Only now, with the phone proven, start capturing the screen.
        session.activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled], reason: "Remote session"
        )
        if !testMode { await DisplayPower.wake() }
        if testMode, ProcessInfo.processInfo.environment["MACREMOTE_TEST_NO_DISPLAY"] == "1" { throw CapabilityProbeError.noDisplay }
        try await source.start()

        var control = session.phone.control
        var controlWorks = true
        if control && !testMode { controlWorks = try await CapabilityProbe.controlWorksSoon() }
        if !controlWorks {
            let listed = AXIsProcessTrusted()
            if !listed { _ = CapabilityProbe.checkAccessibility() }
            control = false
            let why = listed ? CapabilityProbe.staleAccessMessage : "View only until you allow MacRemote in System Settings › Privacy & Security › Accessibility"
            onStatus(why)
            log.record("Control unavailable: \(listed ? "Accessibility entry is stale" : "Accessibility not allowed")")
        }
        // Allowed control but missing the permission: control starts as soon as it is granted.
        var waitingForAccess = session.phone.control && !control
        session.link.setMode(control: control ? InputController(dryRun: testMode, frame: session.frame) : nil, waitingForAccess: waitingForAccess)
        // A phone that may only look can't lift the curtain, so don't leave it down.
        if curtain.isDown, !control { lockAndLift() }
        if !control { phoneDisplay.hide() }
        session.summary?.control = control
        session.summary?.waitingForAccess = waitingForAccess
        onSession(session.summary)
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp))

        var lostFor = 0.0
        var ticks = 0
        var announced = false
        while true {
            try await Task.sleep(for: .milliseconds(500))
            ticks += 1
            if waitingForAccess, ticks % 8 == 0, AXIsProcessTrusted(), CapabilityProbe.controlWorks() {
                waitingForAccess = false
                control = true
                session.link.setMode(control: InputController(dryRun: testMode, frame: session.frame))
                session.summary?.control = true
                session.summary?.waitingForAccess = false
                onSession(session.summary)
                onStatus("\(session.phone.name) is controlling this Mac")
                log.record("\(session.phone.name) can control this Mac now")
            }
            switch peer.connectionState {
            case .connected:
                lostFor = 0
                if !announced {
                    announced = true
                    onStatus("\(session.phone.name) is \(control ? "controlling" : "viewing") this Mac")
                    let route = await self.route(peer)
                    session.summary?.route = route
                    onSession(session.summary)
                    try? phones.noteConnected(id: session.phone.id)
                    onListsChanged()
                    log.record("Session started: \(session.phone.name) (\(session.phone.id.prefix(8))), \(control ? "control" : "view only"), \(route)")
                }
            case .failed, .closed:
                return
            default:
                lostFor += 0.5
            }
            if lostFor > (announced ? 8 : 20) { return }
            if ticks % 10 == 0, peer.connectionState == .connected { await logStats(peer, session: session) }
            // A phone that is a display is in use for as long as someone is at the Mac.
            let idle = phoneDisplay.isOn && !testMode ? min(session.clock.idleFor, PhoneDisplay.macIdleFor) : session.clock.idleFor
            if idle > idleLimit, !(session.files?.isBusy ?? false) { throw IdleTimeout() }
        }
    }

    private struct IdleTimeout: Error {}

    private var soundProblem: (String) -> Void {
        { [weak self] problem in Task { @MainActor in self?.onStatus(problem) } }
    }

    /// Waits until the network routes are known: all of them, or a public one plus a moment for others,
    /// or two seconds at most. Waiting for every route could take five seconds on some networks.
    static func waitForCandidates(_ peer: RTCPeerConnection) async throws {
        var publicSeenAt: Int?
        for tick in 0..<40 where peer.iceGatheringState != .complete {
            let sdp = peer.localDescription?.sdp ?? ""
            if publicSeenAt == nil, sdp.contains("typ srflx") || sdp.contains("typ relay") { publicSeenAt = tick }
            if let seen = publicSeenAt, tick - seen >= 5 { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// The phone asked which displays and windows it can see, or chose one.
    private func handleSourceRequest(_ message: [String: Any], session: Session, source: FrameSource,
                                     reply: @escaping ([String: Any]) -> Void) async {
        // Choosing another display or a single window is for phones allowed to control this Mac.
        guard session.phone.control else {
            return reply(["t": message["t"] as? String == "source" ? "source" : "sources",
                          "error": "This phone is view only, so it shows the main display. Allow control on your Mac to choose."])
        }
        switch message["t"] as? String {
        case "sources":
            let current = source.target
            if testMode {
                return reply(["t": "sources", "current": current.id, "list": [
                    ["id": CaptureTarget.mainDisplay.id, "kind": "display", "name": SyntheticSource.displayName, "detail": "Main display"],
                    ["id": "w:4242", "kind": "window", "name": SyntheticSource.windowNames["w:4242"]!, "detail": "TextEdit"],
                    ["id": "w:4243", "kind": "window", "name": SyntheticSource.windowNames["w:4243"]!, "detail": "Finder"]
                ]])
            }
            do {
                let items = try await CaptureSources.list()
                reply(["t": "sources", "current": current.id, "list": items.map(\.json)])
            } catch {
                reply(["t": "sources", "error": "Couldn't list windows: \(error.localizedDescription)"])
            }
        case "source":
            guard let id = message["id"] as? String, let target = CaptureTarget(id: id) else { return }
            do {
                let name = try await source.select(target)
                session.summary?.showing = name
                onSession(session.summary)
                log.record("\(session.phone.name) switched the picture to \(name)")
                // Showing something else leaves the phone's own display with nobody to see it.
                if phoneDisplay.isOn, source.target != phoneDisplay.target { phoneDisplay.hide() }
                reply(["t": "source", "id": id, "name": name])
            } catch {
                reply(["t": "source", "id": id, "error": error.localizedDescription])
            }
        default:
            break
        }
    }

    /// What the phone may ask for besides input, sent with `mode` so a page never offers what this Mac can't do.
    nonisolated static let abilities = ["view", "watch", "curtain", "actions", "sound", "icons", "levels"]
        + (Desktops.isAvailable ? ["spaces"] : []) + (PhoneDisplay.isAvailable ? ["extend"] : [])

    /// The phone's requests that have an answer. Only phones that control this Mac right now get this far.
    private func handleAsk(_ message: [String: Any], session: Session, reply: @escaping ([String: Any]) -> Void) {
        switch message["q"] as? String {
        case "view":
            session.phoneView(testMode).read(known: (message["g"] as? NSNumber)?.intValue, reply: reply)
        case "view-do":
            session.phoneView(testMode).act(message, reply: reply)
        case "curtain", "watch", "watch-state", "watch-stop", "actions", "icon", "open", "shortcut", "lock", "sound", "levels", "spaces", "space", "extend":
            Task {
                do { reply(try await perform(message, session: session)) } catch { reply(["error": error.localizedDescription]) }
            }
        default:
            reply(["error": "This version of MacRemote can't do that. Update it on your Mac."])
        }
    }

    private func perform(_ message: [String: Any], session: Session) async throws -> [String: Any] {
        let id = message["item"] as? String ?? ""
        switch message["q"] as? String {
        case "curtain":
            if let down = message["on"] as? Bool { try await setCurtain(down, session: session) }
            return ["on": curtain.isDown]
        case "watch":
            try startWatching(message, session: session)
            return watchState(session)
        case "watch-stop":
            if watcher.current?.phoneId == session.phone.id { stopWatching() }
            return watchState(session)
        case "watch-state":
            return watchState(session)
        case "sound":
            session.soundTrack?.set(on: message["on"] as? Bool ?? false)
            return [:]
        case "levels":
            // The phone's own display has no brightness to set; the Mac's still does.
            return levels.answer(message, display: phoneDisplay.isOn ? CGMainDisplayID() : shownDisplay(session))
        case "extend":
            return try await handleExtend(message, session: session)
        case "spaces":
            return desktops(session).list(on: shownDisplay(session))
        case "space":
            let desktops = desktops(session), display = shownDisplay(session)
            // One window fills the phone's picture: show the display instead, or the move couldn't be seen.
            if case .window = session.source?.target, let source = session.source {
                await handleSourceRequest(["t": "source", "id": CaptureTarget.display(display).id], session: session, source: source) { [link = session.link] in
                    link.notify($0)
                }
            }
            if let step = (message["step"] as? NSNumber)?.intValue { return try await desktops.step(step < 0 ? -1 : 1, on: display) }
            if let window = (message["w"] as? NSNumber)?.uint32Value { try await desktops.show(window: window, on: display) }
            else { try await desktops.show(id, on: display) }
            return [:]
        case "actions":
            return await actions.list()
        case "icon":
            guard let png = actions.icon(id) else { throw Failure("No icon") }
            return ["png": png]
        case "open":
            let name = try await actions.open(id)
            log.record("\(session.phone.name) opened \(name)")
            return ["name": name]
        case "shortcut":
            let result = try await actions.runShortcut(id)
            log.record("\(session.phone.name) ran the Shortcut “\(result.name)”")
            return ["name": result.name, "finished": result.finished]
        case "lock":
            log.record("\(session.phone.name) locked this Mac")
            guard await lockMac() else { throw Failure("macOS didn't lock your Mac. Press ⌃⌘Q with the key bar instead.") }
            return [:]
        default:
            return [:]
        }
    }

    private lazy var levels = Levels(testMode: testMode)

    private func desktops(_ session: Session) -> Desktops {
        if let desktops = session.desktops { return desktops }
        let desktops = Desktops(testMode: testMode) { [weak session] in session?.link.input?.press($0, flags: $1) }
        session.desktops = desktops
        return desktops
    }

    private func shownDisplay(_ session: Session) -> CGDirectDisplayID {
        if case let .display(id) = session.source?.target { id } else { CGMainDisplayID() }
    }

    private func watchState(_ session: Session) -> [String: Any] {
        guard let watch = watcher.current, watch.phoneId == session.phone.id else { return ["watching": false] }
        return ["watching": true, "goal": watch.goal.rawValue, "since": Int(watch.started.timeIntervalSince1970)]
    }

    /// How the connection reached the phone, in words, for the activity log.
    private func route(_ peer: RTCPeerConnection) async -> String {
        let report = await peer.statistics()
        guard let pair = report.statistics.values.first(where: { $0.type == "candidate-pair" && $0.values["nominated"] as? Bool == true }) else {
            return "route unknown"
        }
        func end(_ key: String) -> (type: String, address: String) {
            let values = (pair.values[key] as? String).flatMap { report.statistics[$0]?.values }
            return (values?["candidateType"] as? String ?? "?", (values?["address"] ?? values?["ip"]) as? String ?? "")
        }
        let mac = end("localCandidateId"), phone = end("remoteCandidateId")
        if [mac.type, phone.type].contains("relay") { return "through a relay" }
        return LinkReport.isLocal(mac: mac, phone: phone) ? "directly on the local network" : "directly over the internet"
    }

    private func logStats(_ peer: RTCPeerConnection, session: Session) async {
        let report = await peer.statistics()
        guard let video = report.statistics.values.first(where: { $0.type == "outbound-rtp" && $0.values["kind"] as? String == "video" })?.values else { return }
        func number(_ key: String) -> Int { (video[key] as? NSNumber)?.intValue ?? 0 }
        let pair = report.statistics.values.first { $0.type == "candidate-pair" && $0.values["nominated"] as? Bool == true }
        let roundTrip = (pair?.values["currentRoundTripTime"] as? NSNumber)?.doubleValue ?? 0
        let local = (pair?.values["localCandidateId"] as? String).flatMap { report.statistics[$0]?.values["candidateType"] as? String } ?? "?"
        let remote = (pair?.values["remoteCandidateId"] as? String).flatMap { report.statistics[$0]?.values["candidateType"] as? String } ?? "?"
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let seconds = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        let now = Date()
        let cpu = (seconds - lastCPU.seconds) / max(0.1, now.timeIntervalSince(lastCPU.time)) * 100
        lastCPU = (now, seconds)
        let encoded = (frames: number("framesEncoded"), seconds: (video["totalEncodeTime"] as? NSNumber)?.doubleValue ?? 0)
        let encodeMs = encoded.frames > lastEncode.frames
            ? Int((encoded.seconds - lastEncode.seconds) / Double(encoded.frames - lastEncode.frames) * 1000) : 0
        if encoded.frames > lastEncode.frames { session.delays.add(["encodeMs": encodeMs]) }
        lastEncode = encoded
        print("mac fps=\(number("framesPerSecond")) size=\(number("frameWidth"))x\(number("frameHeight")) encodeMs=\(encodeMs)",
              "bytes=\(number("bytesSent")) rttMs=\(Int(roundTrip * 1000)) route=\(local)-\(remote) cpu=\(Int(cpu))%")
    }
}

/// Turns on a sleeping display before capture, which otherwise finds nothing to show.
enum DisplayPower {
    /// Acts like a key press, then gives the display up to four seconds to come on. With a laptop's lid closed
    /// and no other display there is nothing to wake, and capture reports that itself.
    static func wake() async {
        var id: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("MacRemote: a phone is connecting" as CFString, kIOPMUserActiveLocal, &id)
        for _ in 0..<40 where !isOn {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private static var isOn: Bool {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return true }
        return ids.prefix(Int(count)).contains { CGDisplayIsAsleep($0) == 0 && CGDisplayIsActive($0) != 0 }
    }
}

/// One phone's connection, from hello to hang-up.
@MainActor
private final class Session {
    var phone: PairedPhone
    let cid: String
    let link = InputLink()
    let clock = ActivityClock()
    let started = Date()
    let frame = TargetFrame()
    var summary: RemoteController.SessionSummary?
    var files: FileLink?
    var fileChannel: RTCDataChannel?
    var pointerChannel: RTCDataChannel?
    var pointerImages: PointerImages?
    var sound: SoundLink?
    var soundTrack: SoundTrack?
    var desktops: Desktops?
    var takesSoundTrack = false
    var sharp = true
    var delays = LinkReport.Delays()
    var soundChannel: RTCDataChannel?
    let peerEvents = PeerEvents()
    private var viewReader: PhoneViewReader?
    /// The phone's own input counts from its latest stats, for diagnosing lost input.
    var phoneInput = ""
    var task: Task<Void, Never>?
    var source: FrameSource?
    var peer: RTCPeerConnection?
    var channel: RTCDataChannel?
    var activity: NSObjectProtocol?
    private var answer: [String: Any]?
    private var waiter: CheckedContinuation<[String: Any], Error>?
    private var phoneLeft = false

    init(phone: PairedPhone, cid: String) {
        self.phone = phone
        self.cid = cid
    }

    func phoneView(_ testMode: Bool) -> PhoneViewReader {
        if let viewReader { return viewReader }
        let reader = PhoneViewReader(testMode: testMode)
        viewReader = reader
        return reader
    }

    func receiveAnswer(_ message: [String: Any], from sender: String) {
        guard sender == cid, answer == nil else { return }
        answer = message
        waiter?.resume(returning: message)
        waiter = nil
    }

    func phoneLeftRelay(_ sender: String) {
        // Video may continue directly; only fail if we were still waiting for the answer.
        guard sender == cid, answer == nil else { return }
        phoneLeft = true
        waiter?.resume(throwing: RemoteController.Failure("Your phone left before connecting"))
        waiter = nil
    }

    func waitForAnswer(timeout: Double) async throws -> [String: Any] {
        if let answer { return answer }
        if phoneLeft { throw RemoteController.Failure("Your phone left before connecting") }
        let timer = Task { [weak self] in
            try await Task.sleep(for: .seconds(timeout))
            self?.waiter?.resume(throwing: RemoteController.Failure("Your phone did not answer"))
            self?.waiter = nil
        }
        defer { timer.cancel() }
        return try await withCheckedThrowingContinuation { waiter = $0 }
    }

    func cleanUp() {
        waiter?.resume(throwing: CancellationError())
        waiter = nil
        link.input?.stop()
        pointerImages = nil
        pointerChannel?.close()
        sound?.stop()
        soundTrack?.stop()
        soundChannel?.close()
        fileChannel?.close()
        channel?.close()
        peer?.close()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        let source = source
        source?.onFrame = nil
        Task { await source?.stop() }
    }
}

/// Passes on the channels the phone opens. WebRTC asks for the rest of these methods, but nothing here needs them.
private final class PeerEvents: NSObject, RTCPeerConnectionDelegate, @unchecked Sendable {
    var onChannel: ((RTCDataChannel) -> Void)?
    func peerConnection(_ peer: RTCPeerConnection, didOpen channel: RTCDataChannel) { onChannel?(channel) }
    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCSignalingState) {}
    func peerConnection(_ peer: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peer: RTCPeerConnection) {}
    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCIceConnectionState) {}
    func peerConnection(_ peer: RTCPeerConnection, didChange state: RTCIceGatheringState) {}
    func peerConnection(_ peer: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peer: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
}

/// Tells the phone what the pointer looks like (arrow, text bar, hand), each time that changes.
@MainActor
final class PointerImages {
    private var timer: Timer?
    private var last: Data?
    private var lastWidth: CGFloat = 0
    private let frame: TargetFrame

    init(frame: TargetFrame, send: @escaping ([String: Any]) -> Void) {
        self.frame = frame
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check(send) }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check(send)
    }

    deinit { timer?.invalidate() }

    private func check(_ send: ([String: Any]) -> Void) {
        guard let cursor = NSCursor.currentSystem, let tiff = cursor.image.tiffRepresentation else { return }
        let width = frame.current.width
        guard tiff != last || width != lastWidth else { return }
        (last, lastWidth) = (tiff, width)
        let size = cursor.image.size
        // The sharpest version up to three pixels a point; pointers enlarged in Accessibility can hold huge ones.
        let images = (NSBitmapImageRep.imageReps(with: tiff) as? [NSBitmapImageRep] ?? []).sorted { $0.pixelsWide < $1.pixelsWide }
        guard size.width > 0, size.height > 0, let image = images.last(where: { CGFloat($0.pixelsWide) <= size.width * 3 }) ?? images.first,
              let png = image.representation(using: .png, properties: [:]), png.count < 60_000 else { return }
        send(["t": "cursor-image", "png": png.base64EncodedString(), "w": size.width, "h": size.height,
              "x": cursor.hotSpot.x, "y": cursor.hotSpot.y, "of": width])
    }
}

/// When the phone last did something: input, a quality change or file activity.
final class ActivityClock: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date()
    func touch() { lock.withLock { last = Date() } }
    var idleFor: TimeInterval { lock.withLock { Date().timeIntervalSince(last) } }
}

/// Receives the phone's input messages for one connection.
final class InputLink: NSObject, RTCDataChannelDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var current: InputController?
    private var mode: Data?
    /// Test mode only: called for every input message, before it is handled.
    var onInput: (() -> Void)?
    /// The phone asked for the list of displays and windows, or chose one. Reply with the closure.
    var onSourceRequest: (([String: Any], @escaping ([String: Any]) -> Void) -> Void)?
    /// Called for every message from the phone, to keep the session from timing out.
    var onActivity: (() -> Void)?
    /// How much detail the phone wants. Allowed in view-only sessions too.
    var onQuality: ((PictureDetail) -> Void)?
    /// The phone asked for something that has an answer. Reply with the closure.
    var onAsk: (([String: Any], @escaping ([String: Any]) -> Void) -> Void)?
    /// The phone started (or stopped) drawing the pointer itself.
    var onPointer: ((Bool) -> Void)?
    /// Handles the pointer channel, whose messages may be lost or late.
    private(set) lazy var pointer = PointerLink(self)
    /// Test mode keeps clipboard text here instead of touching the Mac's real clipboard.
    var fakeClipboard: String?
    private static let maxClipboardCharacters = 32_000

    var input: InputController? { lock.withLock { current } }
    private var receivedCount = 0
    private var appliedBefore = 0
    /// Messages received on the input channel this session.
    var received: Int { lock.withLock { receivedCount } }
    /// Events applied by this session's input controllers, including replaced ones.
    var applied: Int { lock.withLock { appliedBefore } + (input?.applied ?? 0) }

    /// Sets what the phone may do, and tells it now if the channel is already open.
    /// `waitingForAccess` lets the phone explain that control waits for the Mac's Accessibility permission.
    func setMode(control: InputController?, waitingForAccess: Bool = false) {
        var fields: [String: Any] = ["t": "mode", "control": control != nil, "name": Self.macName]
        if control != nil {
            fields["pointer"] = true
            fields["can"] = RemoteController.abilities
        }
        if waitingForAccess { fields["why"] = "accessibility" }
        let message = (try? JSONSerialization.data(withJSONObject: fields)) ?? Data()
        // Tell the phone where the pointer is, so a zoomed-in picture can follow it.
        control?.onCursor = { [weak self] x, y, n in
            self?.notify(["t": "cursor", "x": (x * 100_000).rounded() / 100_000, "y": (y * 100_000).rounded() / 100_000, "n": n])
        }
        let channel = lock.withLock {
            current?.stop()
            appliedBefore += current?.applied ?? 0
            current = control
            mode = message
            return open
        }
        channel?.sendData(RTCDataBuffer(data: message, isBinary: false))
    }
    private var open: RTCDataChannel?
    /// So a phone paired with several Macs can tell them apart.
    private static let macName = ProcessInfo.processInfo.environment["MACREMOTE_MAC_NAME"] ?? Host.current().localizedName ?? "Mac"

    /// Sends a message to the phone if the channel is open.
    func notify(_ message: [String: Any]) {
        guard let channel = lock.withLock({ open }), let json = try? JSONSerialization.data(withJSONObject: message) else { return }
        channel.sendData(RTCDataBuffer(data: json, isBinary: false))
    }

    /// Text clipboard, on the phone's explicit Copy or Paste tap. Only phones allowed to control the Mac may use it.
    private func handleClipboard(_ data: Data, channel: RTCDataChannel) {
        guard let input, let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["t"] as? String else { return }
        let fake = lock.withLock { fakeClipboard != nil }
        switch type {
        case "clip-get":
            let id = message["id"] as? Int ?? 0
            // With `copy`, press ⌘C first and wait for the clipboard to change, so one tap copies the selection.
            let copyFirst = message["copy"] as? Bool == true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let reply: ([String: Any]) -> Void = { fields in
                    let message = fields.merging(["t": "clip", "id": id]) { current, _ in current }
                    if let json = try? JSONSerialization.data(withJSONObject: message) {
                        channel.sendData(RTCDataBuffer(data: json, isBinary: false))
                    }
                }
                let send: (String?) -> Void = { text in
                    guard let text, !text.isEmpty else { return reply(["error": "The Mac clipboard has no text"]) }
                    reply(["s": String(text.prefix(Self.maxClipboardCharacters)), "truncated": text.count > Self.maxClipboardCharacters])
                }
                guard copyFirst else {
                    return send(fake ? self.lock.withLock { self.fakeClipboard } : NSPasteboard.general.string(forType: .string))
                }
                if fake {
                    // Test mode: the pretend ⌘C copies a pretend selection.
                    input.handle(Data(#"{"t":"key","k":"c","mods":["cmd"]}"#.utf8))
                    let text = "Selected text from the test Mac"
                    self.lock.withLock { self.fakeClipboard = text }
                    return send(text)
                }
                let before = NSPasteboard.general.changeCount
                input.handle(Data(#"{"t":"key","k":"c","mods":["cmd"]}"#.utf8))
                // Apps usually update the clipboard within a few tens of milliseconds; give them up to a second.
                func check(_ attempt: Int) {
                    if NSPasteboard.general.changeCount != before {
                        send(NSPasteboard.general.string(forType: .string))
                    } else if attempt < 33 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { check(attempt + 1) }
                    } else {
                        reply(["error": "Nothing was copied. Select some text on your Mac first."])
                    }
                }
                check(0)
            }
        case "clip-set":
            guard let text = message["s"] as? String, !text.isEmpty else { return }
            let clipped = String(text.prefix(Self.maxClipboardCharacters))
            let paste = message["paste"] as? Bool == true
            DispatchQueue.main.async { [weak self] in
                if fake {
                    self?.lock.withLock { self?.fakeClipboard = clipped }
                    print("clipboard set (\(clipped.count) characters)")
                } else {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(clipped, forType: .string)
                }
                if paste {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        input.handle(Data(#"{"t":"key","k":"v","mods":["cmd"]}"#.utf8))
                    }
                }
            }
        default:
            break
        }
    }

    /// `ask {id, q, …}` gets exactly one `answer {id, …}`, with `error` if it was refused.
    private func handleAsk(_ data: Data, channel: RTCDataChannel) {
        guard data.count < 16_384, let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = message["id"] as? NSNumber else { return }
        // Checks the page makes by itself don't count as the phone being used, or the session could never time out.
        if message["quiet"] as? Bool != true { onActivity?() }
        let reply: ([String: Any]) -> Void = { [weak channel] fields in
            guard let json = try? JSONSerialization.data(withJSONObject: fields.merging(["t": "answer", "id": id]) { $1 }) else { return }
            channel?.sendData(RTCDataBuffer(data: json, isBinary: false))
        }
        guard input != nil else { return reply(["error": "This phone is view only. Allow control on your Mac first."]) }
        onAsk?(message, reply)
    }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        switch channel.readyState {
        case .open:
            if let mode = lock.withLock({ open = channel; return mode }) { channel.sendData(RTCDataBuffer(data: mode, isBinary: false)) }
        case .closing, .closed:
            lock.withLock { open = nil }
            input?.stop()
        default:
            break
        }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary else { return }
        lock.withLock { receivedCount += 1 }
        if buffer.data.starts(with: Data(#"{"t":"ask""#.utf8)) { return handleAsk(buffer.data, channel: channel) }
        onActivity?()
        if buffer.data.count < 512, buffer.data.starts(with: Data(#"{"t":"source"#.utf8)),
           let message = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any] {
            onSourceRequest?(message) { [weak channel] reply in
                if let json = try? JSONSerialization.data(withJSONObject: reply) { channel?.sendData(RTCDataBuffer(data: json, isBinary: false)) }
            }
            return
        }
        if buffer.data.count < 256_000, buffer.data.starts(with: Data(#"{"t":"clip"#.utf8)) {
            handleClipboard(buffer.data, channel: channel)
            return
        }
        if buffer.data.count < 64, let message = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any],
           message["t"] as? String == "quality" {
            onQuality?((message["v"] as? String).flatMap(PictureDetail.init) ?? .sharp)
            return
        }
        if buffer.data.count < 64, buffer.data.starts(with: Data(#"{"t":"pointer"#.utf8)) {
            guard let input, let message = try? JSONSerialization.jsonObject(with: buffer.data) as? [String: Any] else { return }
            let on = message["v"] as? Bool == true
            input.reportCursor(on)
            onPointer?(on)
            return
        }
        onInput?()
        input?.handle(buffer.data)
    }
}

/// Receives pointer positions on their own channel. Only positions are taken there; a click must never be lost.
final class PointerLink: NSObject, RTCDataChannelDelegate, @unchecked Sendable {
    private weak var link: InputLink?
    init(_ link: InputLink) { self.link = link }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {}

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard !buffer.isBinary, buffer.data.count < 128, buffer.data.starts(with: Data(#"{"t":"moveTo""#.utf8)) else { return }
        link?.onActivity?()
        link?.onInput?()
        link?.input?.handle(buffer.data)
    }
}
