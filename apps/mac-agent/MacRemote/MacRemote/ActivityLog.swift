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
