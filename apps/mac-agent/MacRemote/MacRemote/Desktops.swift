import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// The Mac's desktops and full-screen apps ("Spaces"): what's on each, and moving between them.
///
/// macOS has no public way to list or choose them. What's where comes from the window server, read only. Moving is
/// done with macOS's own shortcuts (⌃← and ⌃→, and "Switch to Desktop 1"…), then checked, so the Dock does the
/// switching and nothing is left half-changed. If a future macOS drops a call, the phone isn't offered this at all.
@MainActor
final class Desktops {
    struct Space {
        let id: UInt64
        /// 1, 2, … for desktops, counted across displays as macOS does; nil for a full-screen app.
        let number: Int?
        let display: CGDirectDisplayID
        let isCurrent: Bool
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private struct Window {
        let id: CGWindowID
        let pid: pid_t
        let app: String
        let path: String?
        let title: String
        let frame: CGRect
        let spaces: [UInt64]
    }

    private let testMode: Bool
    private let press: (CGKeyCode, CGEventFlags) -> Void
    private var moving = false
    private var testCurrent = 0

    init(testMode: Bool, press: @escaping (CGKeyCode, CGEventFlags) -> Void) {
        self.testMode = testMode
        self.press = press
    }

    nonisolated static var isAvailable: Bool { Server.shared != nil }

    // MARK: Listing

    /// Every desktop and full-screen app of one display, in order, with its windows as parts of the display.
    func list(on display: CGDirectDisplayID) -> [String: Any] {
        if testMode { return ["list": testList()] }
        let windows = windows()
        let bounds = CGDisplayBounds(display)
        let list: [[String: Any]] = spaces(on: display).map { space in
            let here = windows.filter { $0.spaces.contains(space.id) }
            return [
                "id": String(space.id), "n": name(space, windows: here), "full": space.number == nil, "on": space.isCurrent,
                "w": here.prefix(12).map { window in
                    var json: [String: Any] = [
                        "id": Int(window.id), "n": String((window.title.isEmpty ? window.app : window.title).prefix(80)), "a": window.app,
                        "r": [(window.frame.minX - bounds.minX) / bounds.width, (window.frame.minY - bounds.minY) / bounds.height,
                              window.frame.width / bounds.width, window.frame.height / bounds.height].map { ($0 * 1000).rounded() / 1000 }
                    ]
                    json["p"] = window.path
                    return json
                }
            ]
        }
        return ["list": list, "ratio": bounds.height > 0 ? (bounds.width / bounds.height * 1000).rounded() / 1000 : 1.6]
    }

    func spaces(on display: CGDirectDisplayID) -> [Space] { Server.shared?.spaces().filter { $0.display == display } ?? [] }

    private func name(_ space: Space, windows: [Window]) -> String {
        if let number = space.number { return "Desktop \(number)" }
        // Two apps can share a full screen, side by side.
        var apps: [String] = []
        for window in windows.sorted(by: { $0.frame.minX < $1.frame.minX }) where !apps.contains(window.app) { apps.append(window.app) }
        return apps.isEmpty ? "Full screen" : apps.prefix(2).joined(separator: " and ")
    }

    /// Windows a person would recognise: real ones of real apps, on a desktop, not minimised or hidden.
    private func windows() -> [Window] {
        guard let server = Server.shared,
              let all = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let current = Set(server.spaces().filter(\.isCurrent).map(\.id))
        var apps: [pid_t: NSRunningApplication?] = [:]
        return all.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ProcessInfo.processInfo.processIdentifier,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 200, frame.height >= 150 else { return nil }
            let app = apps[pid] ?? NSRunningApplication(processIdentifier: pid)
            apps[pid] = app
            guard let app, app.activationPolicy == .regular, !app.isHidden else { return nil }
            let spaces = server.spaces(of: id)
            let isOnScreen = info[kCGWindowIsOnscreen as String] as? Bool ?? false
            // One on the desktop being shown that isn't on screen is minimised.
            guard !spaces.isEmpty, isOnScreen || current.isDisjoint(with: spaces) else { return nil }
            return Window(id: id, pid: pid, app: app.localizedName ?? "App", path: app.bundleURL?.path,
                          title: info[kCGWindowName as String] as? String ?? "", frame: frame, spaces: spaces)
        }
    }

    // MARK: Moving

    /// One to the left (-1) or right (1). Returns where that leaves the Mac; at the end of the row it stays put.
    func step(_ direction: Int, on display: CGDirectDisplayID) async throws -> [String: Any] {
        if testMode {
            testCurrent = min(2, max(0, testCurrent + direction))
            print("desktop \(testCurrent)")
            return place(testList().map { ($0["n"] as! String, $0["on"] as! Bool) })
        }
        try begin()
        defer { moving = false }
        let before = spaces(on: display)
        guard let index = before.firstIndex(where: \.isCurrent) else { throw Failure("Couldn't read your Mac's desktops") }
        if before.indices.contains(index + direction) {
            aim(at: display)
            _ = try await stepped(from: before[index].id, direction, on: display)
        }
        let windows = windows()
        return place(spaces(on: display).map { space in (name(space, windows: windows.filter { $0.spaces.contains(space.id) }), space.isCurrent) })
    }

    /// Goes to one desktop or full-screen app.
    func show(_ id: String, on display: CGDirectDisplayID) async throws {
        if testMode {
            testCurrent = Int(id) ?? 0
            return print("desktop \(testCurrent)")
        }
        try begin()
        defer { moving = false }
        guard let target = UInt64(id) else { return }
        try await go(to: target, on: display)
    }

    /// Goes to a window wherever it is, and brings it to the front of its app and its app to the front.
    func show(window id: CGWindowID, on display: CGDirectDisplayID) async throws {
        if testMode {
            testCurrent = testList().firstIndex { ($0["w"] as! [[String: Any]]).contains { $0["id"] as? Int == Int(id) } } ?? testCurrent
            return print("desktop \(testCurrent) window \(id)")
        }
        try begin()
        defer { moving = false }
        guard let window = windows().first(where: { $0.id == id }) else { throw Failure("That window has closed") }
        let here = spaces(on: display)
        if let current = here.first(where: \.isCurrent), !window.spaces.contains(current.id),
           let target = here.first(where: { window.spaces.contains($0.id) }) {
            try await go(to: target.id, on: display)
        }
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        await Self.raise(id, of: window.pid)
    }

    private func begin() throws {
        guard !moving else { throw Failure("Your Mac is still switching") }
        moving = true
    }

    private func go(to target: UInt64, on display: CGDirectDisplayID) async throws {
        let all = spaces(on: display)
        guard let goal = all.firstIndex(where: { $0.id == target }) else { throw Failure("That desktop has closed") }
        guard let start = all.firstIndex(where: \.isCurrent), start != goal else { return }
        aim(at: display)
        // Straight there when macOS has a shortcut for it and it's more than next door; otherwise one at a time.
        if abs(goal - start) > 1, let number = all[goal].number, number <= 16, let server = Server.shared,
           await server.use(shortcut: Int32(117 + number), press: press),
           await changed(from: all[start].id, on: display) == target { return }
        for _ in 0..<all.count * 2 {
            let now = spaces(on: display)
            guard let at = now.firstIndex(where: \.isCurrent), let goal = now.firstIndex(where: { $0.id == target }) else { break }
            if at == goal { return }
            _ = try await stepped(from: now[at].id, goal > at ? 1 : -1, on: display)
        }
        throw Failure("Your Mac didn't switch. Try again.")
    }

    private func stepped(from current: UInt64, _ direction: Int, on display: CGDirectDisplayID) async throws -> UInt64 {
        if await Server.shared?.use(shortcut: direction < 0 ? 79 : 81, press: press) != true {
            press(CGKeyCode(direction < 0 ? kVK_LeftArrow : kVK_RightArrow), .maskControl)
        }
        guard let next = await changed(from: current, on: display) else {
            throw Failure("Your Mac didn't switch. A question or a menu may be open on it.")
        }
        return next
    }

    /// Waits for macOS to be on another space, and says which.
    private func changed(from current: UInt64, on display: CGDirectDisplayID) async -> UInt64? {
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(25))
            if let now = spaces(on: display).first(where: \.isCurrent)?.id, now != current { return now }
        }
        return nil
    }

    /// With several displays, the shortcuts act on the one with the pointer.
    private func aim(at display: CGDirectDisplayID) {
        let bounds = CGDisplayBounds(display)
        guard let pointer = CGEvent(source: nil)?.location, !bounds.contains(pointer) else { return }
        CGWarpMouseCursorPosition(CGPoint(x: bounds.midX, y: bounds.midY))
    }

    private nonisolated static func raise(_ id: CGWindowID, of pid: pid_t) async {
        guard let number = Server.shared?.windowNumber else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        // The app lists a window only once its desktop is showing.
        for _ in 0..<8 {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
            for window in value as? [AXUIElement] ?? [] {
                var found: CGWindowID = 0
                guard number(window, &found) == .success, found == id else { continue }
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func place(_ all: [(name: String, isCurrent: Bool)]) -> [String: Any] {
        let at = all.firstIndex(where: \.isCurrent) ?? 0
        return ["n": all.indices.contains(at) ? all[at].name : "Desktop", "at": at, "of": all.count]
    }

    private func testList() -> [[String: Any]] {
        // Finder is always open, so its icon stands in for any app's.
        let notes = "/System/Library/CoreServices/Finder.app", safari = notes, mail = "/System/Applications/Mail.app"
        let all: [[String: Any]] = [
            ["n": "Desktop 1", "full": false, "w": [
                ["id": 4242, "n": "Launch plan", "a": "Notes", "p": notes, "r": [0.08, 0.1, 0.5, 0.6]],
                ["id": 4243, "n": "Inbox", "a": "Mail", "p": mail, "r": [0.45, 0.3, 0.5, 0.62]]]],
            ["n": "Desktop 2", "full": false, "w": [[String: Any]]()],
            ["n": "Safari", "full": true, "w": [["id": 13, "n": "Apple", "a": "Safari", "p": safari, "r": [0, 0, 1, 1]]]]
        ]
        return all.enumerated().map { index, space in space.merging(["id": String(index), "on": index == testCurrent]) { $1 } }
    }
}

/// The few window-server calls this needs. `shared` is nil if any of them is missing.
private final class Server: @unchecked Sendable {
    typealias WindowNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    static let shared = Server()

    private let connection: Int32
    private let copySpaces: @convention(c) (Int32) -> Unmanaged<CFArray>?
    private let copyWindowSpaces: @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private let shortcutValue: @convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32
    private let shortcutIsOn: @convention(c) (Int32) -> Bool
    private let setShortcut: @convention(c) (Int32, Bool) -> Int32
    let windowNumber: WindowNumber?

    private init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: type) } }
        guard let main = find("SLSMainConnectionID", (@convention(c) () -> Int32).self),
              let copySpaces = find("SLSCopyManagedDisplaySpaces", (@convention(c) (Int32) -> Unmanaged<CFArray>?).self),
              let copyWindowSpaces = find("SLSCopySpacesForWindows", (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?).self),
              let value = find("CGSGetSymbolicHotKeyValue", (@convention(c) (Int32, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt16>, UnsafeMutablePointer<UInt32>) -> Int32).self),
              let isOn = find("CGSIsSymbolicHotKeyEnabled", (@convention(c) (Int32) -> Bool).self),
              let set = find("CGSSetSymbolicHotKeyEnabled", (@convention(c) (Int32, Bool) -> Int32).self) else { return nil }
        connection = main()
        self.copySpaces = copySpaces
        self.copyWindowSpaces = copyWindowSpaces
        shortcutValue = value
        shortcutIsOn = isOn
        setShortcut = set
        windowNumber = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: WindowNumber.self) }
    }

    func spaces() -> [Desktops.Space] {
        let displays = copySpaces(connection)?.takeRetainedValue() as? [[String: Any]] ?? []
        var number = 0
        return displays.flatMap { display -> [Desktops.Space] in
            let current = ((display["Current Space"] as? [String: Any])?["id64"] as? NSNumber)?.uint64Value
            // "Main" when all displays share one set of desktops.
            let uuid = (display["Display Identifier"] as? String).flatMap { CFUUIDCreateFromString(nil, $0 as CFString) }
            let id = uuid.map(CGDisplayGetDisplayIDFromUUID).flatMap { $0 == 0 ? nil : $0 } ?? CGMainDisplayID()
            return (display["Spaces"] as? [[String: Any]] ?? []).compactMap { space in
                guard let space64 = (space["id64"] as? NSNumber)?.uint64Value else { return nil }
                // 0 is a desktop, 4 a full-screen app; macOS keeps others for itself.
                switch (space["type"] as? NSNumber)?.intValue {
                case 0:
                    number += 1
                    return .init(id: space64, number: number, display: id, isCurrent: space64 == current)
                case 4: return .init(id: space64, number: nil, display: id, isCurrent: space64 == current)
                default: return nil
                }
            }
        }
    }

    func spaces(of window: CGWindowID) -> [UInt64] {
        (copyWindowSpaces(connection, 7, [NSNumber(value: window)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []).map(\.uint64Value)
    }

    /// Presses one of macOS's own shortcuts as it's set on this Mac. One that's switched off is on just for that moment.
    @MainActor func use(shortcut: Int32, press: (CGKeyCode, CGEventFlags) -> Void) async -> Bool {
        var character: UInt16 = 0, key: UInt16 = 0, flags: UInt32 = 0
        guard shortcutValue(shortcut, &character, &key, &flags) == 0, key != UInt16.max else { return false }
        let wasOn = shortcutIsOn(shortcut)
        if !wasOn, setShortcut(shortcut, true) != 0 { return false }
        press(CGKeyCode(key), CGEventFlags(rawValue: UInt64(flags)))
        if !wasOn {
            try? await Task.sleep(for: .milliseconds(150))
            _ = setShortcut(shortcut, false)
        }
        return true
    }
}
