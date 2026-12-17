import AppKit

/// One-tap actions for the phone: open an app or run a Shortcut. Only things from the latest list can be named,
/// so a message can't open an arbitrary file or pass its own options to a command.
@MainActor
final class MacActions {
    private let testMode: Bool
    private var apps: [String: URL] = [:]
    private var shortcuts: [String: String] = [:]

    init(testMode: Bool) { self.testMode = testMode }

    func list() async -> [String: Any] {
        if testMode {
            // Apple's own apps, so a test shows a real drawer without naming what's installed here. Opening them only prints.
            let found = Self.installedApps().filter { $0.path.hasPrefix("/System/") }
            apps = Dictionary(found.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
            shortcuts = ["A1": "Good Morning", "B2": "Empty Downloads", "C3": "Start Focus Time", "D4": "Text Last Image"]
            return [
                "apps": found.map { url in
                    let name = url.deletingPathExtension().lastPathComponent
                    return ["id": url.path, "n": name, "run": ["Finder", "Notes", "Mail"].contains(name)] as [String: Any]
                },
                "shortcuts": shortcuts.sorted { $0.key < $1.key }.map { ["id": $0.key, "n": $0.value] }
            ]
        }
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { $0.bundleURL?.standardizedFileURL.path })
        let found = await Task.detached { Self.installedApps() }.value
        apps = Dictionary(found.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let lines = await Self.run(["list", "--show-identifiers"], seconds: 6)?.output.split(separator: "\n") ?? []
        let parsed = lines.compactMap { Self.shortcut(String($0)) }
        shortcuts = Dictionary(parsed, uniquingKeysWith: { first, _ in first })
        return [
            "apps": found.map { url in
                var app: [String: Any] = ["id": url.path, "n": FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")]
                if running.contains(url.path) { app["run"] = true }
                return app
            },
            "shortcuts": parsed.map { ["id": $0.0, "n": $0.1] }
        ]
    }

    /// "Good Morning (1F0A…)" → its identifier and name.
    nonisolated static func shortcut(_ line: String) -> (String, String)? {
        guard line.hasSuffix(")"), let open = line.lastIndex(of: "(") else { return nil }
        let id = String(line[line.index(after: open)...].dropLast())
        let name = line[..<open].trimmingCharacters(in: .whitespaces)
        return UUID(uuidString: id) != nil && !name.isEmpty ? (id, name) : nil
    }

    private nonisolated static func installedApps() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")
        let folders = [URL(filePath: "/Applications"), URL(filePath: "/Applications/Utilities"), URL(filePath: "/System/Applications"),
                       URL(filePath: "/System/Applications/Utilities"), home]
        let found = folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] }
            .filter { $0.pathExtension == "app" } + [URL(filePath: "/System/Library/CoreServices/Finder.app")]
        // Safari's entry in Applications is a link into a system volume; its name is what people look for.
        return found.map(\.standardizedFileURL)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// An app's icon as a small PNG, for the phone's drawer and lists. Only apps the phone was told about: installed or open ones.
    func icon(_ id: String) -> String? {
        // Safari's place in Applications is a link; its icon would carry an arrow.
        let listed = apps[id] ?? NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == id }?.bundleURL
        guard let url = listed?.resolvingSymlinksInPath(), FileManager.default.fileExists(atPath: url.path) else { return nil }
        let pixels = 144 // 60 points in the phone's app drawer
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        return bitmap.representation(using: .png, properties: [:])?.base64EncodedString()
    }

    func open(_ id: String) async throws -> String {
        guard let url = apps[id] else { throw RemoteController.Failure("That app isn't on this Mac any more.") }
        let name = url.deletingPathExtension().lastPathComponent
        if testMode {
            print("open \(name)")
            return name
        }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: options)
        return name
    }

    /// Runs a Shortcut. Long ones keep going after the phone is told they started.
    func runShortcut(_ id: String) async throws -> (name: String, finished: Bool) {
        guard let name = shortcuts[id] else { throw RemoteController.Failure("That Shortcut isn't on this Mac any more.") }
        if testMode {
            print("shortcut \(name)")
            return (name, true)
        }
        guard let result = await Self.run(["run", id], seconds: 8) else { return (name, false) }
        guard result.status == 0 else { throw RemoteController.Failure("“\(name)” didn't finish. Open Shortcuts on your Mac to see why.") }
        return (name, true)
    }

    /// Nil when it's still running after `seconds`; it's left to finish.
    private nonisolated static func run(_ arguments: [String], seconds: Double) async -> (status: Int32, output: String)? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/shortcuts")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (1, "") }
        return await withCheckedContinuation { continuation in
            let once = Once(continuation)
            DispatchQueue.global().async {
                let output = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                once.finish((process.terminationStatus, String(decoding: output, as: UTF8.self)))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { once.finish(nil) }
        }
    }

    private final class Once: @unchecked Sendable {
        typealias Result = (status: Int32, output: String)?
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Result, Never>?
        init(_ continuation: CheckedContinuation<Result, Never>) { self.continuation = continuation }
        func finish(_ result: Result) { lock.withLock { let waiting = continuation; continuation = nil; return waiting }?.resume(returning: result) }
    }
}
