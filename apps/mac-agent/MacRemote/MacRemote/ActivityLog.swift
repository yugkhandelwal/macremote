import Foundation

/// A short local record of who connected and what they did: pairing, sessions, refusals and file transfers.
/// It never holds screen pixels, key presses, clipboard text, file contents, pairing codes or keys.
/// Kept to the last 90 days and at most 2,000 lines.
final class ActivityLog: @unchecked Sendable {
    static let maxLines = 2000
    static let maxAge: TimeInterval = 90 * 24 * 3600

    let file: URL
    private let lock = NSLock()
    private let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter
    }()

    /// Called after each new line, from whichever thread wrote it.
    var onRecord: (@Sendable () -> Void)?

    struct Event: Equatable, Identifiable {
        let id: String
        let date: Date
        let text: String
        /// The line as logged, which tells what kind of event it was.
        let raw: String
    }

    /// The newest events worth showing in the window. Leaves out lines kept only for finding faults.
    func recent(_ count: Int) -> [Event] {
        let lines = lock.withLock { (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n") ?? [] }
        var events: [Event] = []
        for (index, line) in lines.enumerated().reversed() {
            guard events.count < count else { break }
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2, let date = stamp.date(from: String(parts[0])) else { continue }
            let text = parts[1].trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("Input check:") || text.hasPrefix("Activity log opened") { continue }
            if text.contains("Replaced by a new connection") {
                // The same phone carried straight on, so its newer "connected" line says nothing new.
                if events.last?.text.contains(" connected") == true { events.removeLast() }
                continue
            }
            // A phone that keeps trying would fill the list with one line.
            if events.last?.text == Self.plain(text) { continue }
            events.append(Event(id: "\(index) \(line)", date: date, text: Self.plain(text), raw: text))
        }
        return events
    }

    /// The log's wording as a person would say it, without key fragments.
    private static func plain(_ logged: String) -> String {
        let text = logged.replacingOccurrences(of: #" \([A-Za-z0-9_-]{8}\)"#, with: "", options: .regularExpression)
        if let match = text.wholeMatch(of: /Session started: (.+), (control|view only), (.+)/) {
            return "\(match.1) connected \(match.3)\(match.2 == "control" ? "" : ", view only")"
        }
        if let match = text.wholeMatch(of: /Session ended: (.+?), (\d+) min\. (.+)/) {
            let minutes = match.2 == "0" ? "less than a minute" : "\(match.2) min"
            let reason = String(match.3)
            return reason == "Your phone disconnected" || reason.hasPrefix("Lost the connection")
                ? "\(match.1) \(reason.hasPrefix("Lost") ? "lost its connection" : "disconnected") after \(minutes)"
                : reason.contains(match.1) ? reason : "\(reason) (\(match.1), \(minutes))"
        }
        return text
    }

    init(file: URL) {
        self.file = file
        trim()
    }

    func record(_ event: String) {
        // One event per line, whatever the text contains.
        let clean = event.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        let line = "\(stamp.string(from: Date()))  \(clean)\n"
        lock.withLock {
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(line.utf8))
            } else {
                try? Data(line.utf8).write(to: file, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
        }
        if Int.random(in: 0..<100) == 0 { trim() }
        onRecord?()
    }

    /// Drops lines older than 90 days and keeps at most the newest 2,000.
    func trim() {
        lock.withLock {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return }
            let cutoff = Date().addingTimeInterval(-Self.maxAge)
            var lines = text.split(separator: "\n", omittingEmptySubsequences: true).filter { line in
                guard let date = stamp.date(from: String(line.prefix { $0 != " " })) else { return true }
                return date >= cutoff
            }
            if lines.count > Self.maxLines { lines.removeFirst(lines.count - Self.maxLines) }
            let trimmed = lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
            guard trimmed != text else { return }
            try? Data(trimmed.utf8).write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }
}
