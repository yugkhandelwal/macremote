import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Turns phone messages into mouse and keyboard events inside whatever the phone is shown (a display or a window).
/// Messages are small JSON objects; see packages/protocol/README.md.
final class InputController: @unchecked Sendable {
    private static let maxMessageBytes = 2048
    private static let maxMessagesPerSecond = 400
    private static let doubleClickSeconds = 0.45

    private let queue = DispatchQueue(label: "MacRemote.input", qos: .userInteractive)
    private let dryRun: Bool
    private let frame: TargetFrame
    private var held: Set<UInt32> = []
    private var lastClick = (time: 0.0, point: CGPoint.zero, button: UInt32.max, count: 0)
    private var window = (start: 0.0, count: 0)
    private var enabled = true
    private var lastCursorReport = 0.0
    /// Called with the pointer's position within the shown picture (0–1; outside that range when it's on another
    /// display) and the number of the last position applied, at most 30 times a second.
    var onCursor: ((Double, Double, Int) -> Void)?
    /// The newest numbered position applied. Positions can arrive late on the pointer channel; older ones are ignored.
    private var lastNumber = 0
    private var reporter: DispatchSourceTimer?
    private var reported = (point: CGPoint(x: -1, y: -1), bounds: CGRect.null, number: -1)

    /// With `dryRun`, events are printed instead of posted, so tests never move the real pointer.
    init(dryRun: Bool, frame: TargetFrame) {
        self.dryRun = dryRun
        self.frame = frame
    }

    func handle(_ data: Data) {
        guard data.count <= Self.maxMessageBytes,
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["t"] as? String else { return }
        queue.async { [self] in
            guard enabled, withinRateLimit() else { return }
            apply(type, message)
            appliedCount += 1
        }
    }

    /// Releases held buttons and ignores later messages. Called whenever the session ends.
    private var appliedCount = 0
    /// Messages applied so far, for diagnosing lost input.
    var applied: Int { queue.sync { appliedCount } }

    func stop() {
        queue.sync {
            enabled = false
            reporter?.cancel()
            reporter = nil
            releaseAll()
        }
    }

    /// The phone draws the pointer itself: keep telling it where the pointer is, whoever moves it.
    func reportCursor(_ on: Bool) {
        queue.async { [self] in
            reporter?.cancel()
            reporter = nil
            guard on, enabled else { return }
            reported.number = -1
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: 1.0 / 30)
            timer.setEventHandler { [weak self] in self?.report() }
            timer.resume()
            reporter = timer
        }
    }

    private func report() {
        let point = cursor, bounds = displayBounds
        guard bounds.width > 0, bounds.height > 0, (point, bounds, lastNumber) != (reported.point, reported.bounds, reported.number) else { return }
        reported = (point, bounds, lastNumber)
        onCursor?((point.x - bounds.minX) / bounds.width, (point.y - bounds.minY) / bounds.height, lastNumber)
    }

    private func withinRateLimit() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if now - window.start >= 1 { window = (now, 0) }
        window.count += 1
        return window.count <= Self.maxMessagesPerSecond
    }

    private func apply(_ type: String, _ message: [String: Any]) {
        let flags = Self.flags(message["mods"])
        switch type {
        case "move":
            guard let dx = number(message["dx"]), let dy = number(message["dy"]) else { return }
            let bounds = displayBounds
            let current = cursor
            moveTo(CGPoint(x: current.x + dx * bounds.width, y: current.y + dy * bounds.width), flags: flags)
        case "moveTo":
            guard let x = number(message["x"]), let y = number(message["y"]) else { return }
            if let number = (message["n"] as? NSNumber)?.intValue {
                guard number > lastNumber else { return }
                lastNumber = number
            }
            let bounds = displayBounds
            moveTo(CGPoint(x: bounds.minX + x * bounds.width, y: bounds.minY + y * bounds.height), flags: flags)
        case "down", "up", "click":
            guard let button = button(message["b"]) else { return }
            if type != "up" { press(button, down: true, flags: flags) }
            if type != "down" { press(button, down: false, flags: flags) }
        case "scroll":
            guard let dx = number(message["dx"]), let dy = number(message["dy"]) else { return }
            post(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                         wheel1: Int32(clamping: Int(dy.rounded())), wheel2: Int32(clamping: Int(dx.rounded())), wheel3: 0),
                 flags: flags, label: "scroll \(Int(dx)),\(Int(dy))")
        case "key":
            guard let name = message["k"] as? String, let code = Self.keyCodes[name.lowercased()] else { return }
            tap(code, flags: flags, name: name)
        case "media":
            guard let name = message["k"] as? String, let code = Self.mediaKeys[name] else { return }
            pressMediaKey(code, label: name)
        case "text":
            guard let text = message["s"] as? String, text.count <= 256 else { return }
            let units = Array(text.utf16)
            for start in stride(from: 0, to: units.count, by: 16) {
                let chunk = Array(units[start..<min(start + 16, units.count)])
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                    event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                    post(event, flags: [], label: "text \(chunk.count) characters \(down ? "down" : "up")")
                }
            }
        default:
            return
        }
    }

    /// A shortcut of the Mac's own, pressed for the phone (moving between desktops).
    func press(_ code: CGKeyCode, flags: CGEventFlags) {
        queue.async { [self] in
            guard enabled else { return }
            tap(code, flags: flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]), name: String(code))
        }
    }

    private func tap(_ code: CGKeyCode, flags: CGEventFlags, name: String) {
        pressModifiers(flags, down: true)
        for down in [true, false] {
            post(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down), flags: flags.union(Self.ownFlags(code)),
                 label: "key \(name) \(down ? "down" : "up")")
        }
        pressModifiers(flags, down: false)
    }

    private var displayBounds: CGRect { frame.current }
    /// Where the pointer is. macOS applies a posted move a moment later, so just after one, trust what was posted;
    /// otherwise a tap's click could land where the pointer used to be.
    private var cursor: CGPoint {
        if ProcessInfo.processInfo.systemUptime - lastMove.time < (dryRun ? .infinity : 0.1) { return lastMove.point }
        return CGEvent(source: nil)?.location ?? .zero
    }
    private var lastMove = (time: -1.0, point: CGPoint.zero)

    private func moveTo(_ target: CGPoint, flags: CGEventFlags) {
        let bounds = displayBounds
        let point = CGPoint(x: min(max(target.x, bounds.minX), bounds.maxX - 1),
                            y: min(max(target.y, bounds.minY), bounds.maxY - 1))
        let type: CGEventType = held.contains(CGMouseButton.left.rawValue) ? .leftMouseDragged
            : held.contains(CGMouseButton.right.rawValue) ? .rightMouseDragged : .mouseMoved
        let button: CGMouseButton = type == .rightMouseDragged ? .right : .left
        post(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button),
             flags: flags.union(dragFlags), label: "\(type == .mouseMoved ? "move" : "drag") \(Int(point.x)),\(Int(point.y))")
        let now = ProcessInfo.processInfo.systemUptime
        lastMove = (now, point)
        if reporter == nil, now - lastCursorReport >= 1.0 / 30, bounds.width > 0, bounds.height > 0 {
            lastCursorReport = now
            let x = ((point.x - bounds.minX) / bounds.width * 1000).rounded() / 1000
            let y = ((point.y - bounds.minY) / bounds.height * 1000).rounded() / 1000
            onCursor?(x, y, lastNumber)
        }
    }

    private func press(_ button: CGMouseButton, down: Bool, flags: CGEventFlags) {
        if down == held.contains(button.rawValue) { return }
        let point = cursor
        if down {
            let now = ProcessInfo.processInfo.systemUptime
            let repeated = now - lastClick.time < Self.doubleClickSeconds && lastClick.button == button.rawValue
                && hypot(point.x - lastClick.point.x, point.y - lastClick.point.y) < 6
            lastClick = (now, point, button.rawValue, repeated ? min(lastClick.count + 1, 3) : 1)
            held.insert(button.rawValue)
        } else {
            held.remove(button.rawValue)
        }
        // ⌘, ⇧, ⌥ or ⌃ stays pressed from the click until the button comes up, so ⌥-drag copies as it does at the Mac.
        if down, dragFlags.isEmpty {
            dragFlags = flags
            pressModifiers(flags, down: true)
        }
        let type: CGEventType = switch (button, down) {
        case (.right, true): .rightMouseDown
        case (.right, false): .rightMouseUp
        case (_, true): .leftMouseDown
        case (_, false): .leftMouseUp
        }
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: Int64(lastClick.count))
        post(event, flags: flags.union(dragFlags), label: "\(button == .right ? "right" : "left") \(down ? "down" : "up") x\(lastClick.count)")
        if held.isEmpty {
            pressModifiers(dragFlags, down: false)
            dragFlags = []
        }
    }

    private var dragFlags: CGEventFlags = []

    /// Presses or releases ⌘, ⇧, ⌥ and ⌃ themselves around a shortcut. Without the release, macOS takes them as
    /// still held: the next tap on a Dock icon is then a ⌘-click, which shows the app in Finder.
    private func pressModifiers(_ flags: CGEventFlags, down: Bool) {
        var pressed: CGEventFlags = down ? [] : flags
        for (flag, code) in Self.modifierKeys where flags.contains(flag) {
            if down { pressed.insert(flag) } else { pressed.remove(flag) }
            post(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down), flags: pressed,
                 label: "modifier \(code) \(down ? "down" : "up")")
        }
    }

    private static let modifierKeys: [(CGEventFlags, Int)] = [
        (.maskCommand, kVK_Command), (.maskShift, kVK_Shift), (.maskAlternate, kVK_Option), (.maskControl, kVK_Control)
    ]

    /// The flags a real keyboard sends with these keys.
    private static func ownFlags(_ code: CGKeyCode) -> CGEventFlags {
        switch Int(code) {
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow: [.maskSecondaryFn, .maskNumericPad]
        case kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6,
             kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12: .maskSecondaryFn
        default: []
        }
    }

    private func releaseAll() {
        for raw in held {
            if let button = CGMouseButton(rawValue: raw) { press(button, down: false, flags: []) }
        }
    }

    /// The Mac's special keys, as on its keyboard's top row (NX_KEYTYPE_* in IOKit's ev_keymap.h).
    static let mediaKeys: [String: Int] = [
        "volume-up": 0, "volume-down": 1, "brightness-up": 2, "brightness-down": 3, "mute": 7,
        "play": 16, "next": 17, "previous": 18
    ]

    /// Presses a special key. macOS shows its usual volume or brightness overlay, so the phone sees the change.
    private func pressMediaKey(_ code: Int, label: String) {
        if dryRun { return print("input media \(label)") }
        DispatchQueue.main.async {
            for down in [true, false] {
                let state = down ? 0xA00 : 0xB00
                NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state)),
                                   timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: (code << 16) | state, data2: -1)?
                    .cgEvent?.post(tap: .cghidEventTap)
            }
        }
    }

    private func post(_ event: CGEvent?, flags: CGEventFlags, label: String) {
        guard let event else { return }
        // A new event starts with whatever macOS thinks is held. Only Caps Lock may come from there: anything else
        // would turn a plain tap or key into a shortcut.
        event.flags = event.flags.intersection([.maskAlphaShift, .maskNonCoalesced]).union(flags)
        if dryRun {
            print("input \(label)\(flags.isEmpty ? "" : " flags=\(flags.rawValue)")")
        } else {
            event.post(tap: .cghidEventTap)
        }
    }

    private func number(_ value: Any?) -> Double? {
        guard let value = (value as? NSNumber)?.doubleValue, value.isFinite, abs(value) <= 10_000 else { return nil }
        return value
    }

    private func button(_ value: Any?) -> CGMouseButton? {
        switch (value as? NSNumber)?.intValue {
        case 0: .left
        case 2: .right
        default: nil
        }
    }

    private static func flags(_ value: Any?) -> CGEventFlags {
        var flags: CGEventFlags = []
        for name in value as? [String] ?? [] {
            switch name {
            case "cmd": flags.insert(.maskCommand)
            case "opt": flags.insert(.maskAlternate)
            case "ctrl": flags.insert(.maskControl)
            case "shift": flags.insert(.maskShift)
            default: break
            }
        }
        return flags
    }

    private static let keyCodes: [String: CGKeyCode] = {
        var codes: [String: Int] = [
            "enter": kVK_Return, "tab": kVK_Tab, "space": kVK_Space, " ": kVK_Space, "backspace": kVK_Delete,
            "delete": kVK_ForwardDelete, "escape": kVK_Escape, "home": kVK_Home, "end": kVK_End,
            "pageup": kVK_PageUp, "pagedown": kVK_PageDown, "arrowleft": kVK_LeftArrow,
            "arrowright": kVK_RightArrow, "arrowup": kVK_UpArrow, "arrowdown": kVK_DownArrow,
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
            "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
            "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z, "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
            "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
            "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma,
            ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, "`": kVK_ANSI_Grave
        ]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        for (index, code) in functionKeys.enumerated() { codes["f\(index + 1)"] = code }
        return codes.mapValues { CGKeyCode($0) }
    }()
}
