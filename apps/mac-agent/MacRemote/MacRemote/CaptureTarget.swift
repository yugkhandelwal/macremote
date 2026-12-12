import AppKit
import ScreenCaptureKit

/// What the phone sees: a whole display, or one app window.
enum CaptureTarget: Equatable, Sendable {
    case display(CGDirectDisplayID)
    case window(CGWindowID)

    static var mainDisplay: CaptureTarget { .display(CGMainDisplayID()) }

    var id: String {
        switch self {
        case let .display(id): "d:\(id)"
        case let .window(id): "w:\(id)"
        }
    }

    init?(id: String) {
        let parts = id.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let number = UInt32(parts[1]) else { return nil }
        switch parts[0] {
        case "d": self = .display(number)
        case "w": self = .window(number)
        default: return nil
        }
    }
}

/// The rectangle on the Mac, in global screen points (top-left origin), that the phone's picture shows.
/// Capture sets it; input maps the phone's touches into it.
final class TargetFrame: @unchecked Sendable {
    private let lock = NSLock()
    private var rect = CGDisplayBounds(CGMainDisplayID())

    var current: CGRect {
        get { lock.withLock { rect } }
        set { lock.withLock { rect = newValue } }
    }
}

/// Displays and windows that can be shown on the phone.
enum CaptureSources {
    struct Item {
        let target: CaptureTarget
        let name: String
        let detail: String

        var json: [String: Any] {
            ["id": target.id, "kind": { if case .display = target { "display" } else { "window" } }(), "name": name, "detail": detail]
        }
    }

    static func displayName(_ id: CGDirectDisplayID) -> String {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?
            .localizedName ?? "Display"
    }

    /// Windows worth showing: normal app windows of other apps, on screen and big enough to use.
    static func usableWindows(_ content: SCShareableContent) -> [SCWindow] {
        let own = ProcessInfo.processInfo.processIdentifier
        return content.windows.filter { window in
            window.windowLayer == 0 && window.isOnScreen && window.frame.width >= 200 && window.frame.height >= 150
                && window.owningApplication != nil && window.owningApplication?.processID != own
        }
    }

    static func list() async throws -> [Item] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let displays = content.displays.map { display in
            Item(target: .display(display.displayID), name: displayName(display.displayID),
                 detail: display.displayID == CGMainDisplayID() ? "Main display" : "\(display.width) × \(display.height)")
        }
        let windows = usableWindows(content)
            .sorted { ($0.owningApplication?.applicationName ?? "") < ($1.owningApplication?.applicationName ?? "") }
            .map { window in
                let app = window.owningApplication?.applicationName ?? "Window"
                let title = window.title.flatMap { $0.isEmpty ? nil : $0 } ?? app
                return Item(target: .window(window.windowID), name: title, detail: app)
            }
        return displays + windows
    }

    /// A window's current frame in global points, or nil once it's gone.
    static func windowFrame(_ id: CGWindowID) -> CGRect? {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return rect
    }

    /// Brings a window's app to the front, so clicks from the phone reach that window.
    static func raise(_ id: CGWindowID) {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
    }

    /// Points to pixels for whichever screen holds most of `rect`.
    static func scale(for rect: CGRect) -> CGFloat {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        // NSScreen frames use a bottom-left origin; convert the window rect to match.
        let flipped = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
        let screen = NSScreen.screens.max { a, b in
            a.frame.intersection(flipped).width * a.frame.intersection(flipped).height
                < b.frame.intersection(flipped).width * b.frame.intersection(flipped).height
        }
        return screen?.backingScaleFactor ?? 2
    }
}
