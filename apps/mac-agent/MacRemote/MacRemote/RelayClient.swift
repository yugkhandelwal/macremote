import Foundation

/// One WebSocket connection from this Mac to its room on the relay.
final class RelayClient: @unchecked Sendable {
    struct Closed: LocalizedError { var errorDescription: String? { "The relay connection closed" } }

    private let task: URLSessionWebSocketTask
    private let lock = NSLock()
    private var heard = Date()

    init(url: URL) {
        task = URLSession.shared.webSocketTask(with: url)
        task.maximumMessageSize = 256 * 1024
        task.resume()
    }

    /// When the relay last sent anything, a pong included. A connection that has gone quiet is dead:
    /// after a network change the socket stays open on this side while the relay can no longer reach it.
    var lastHeard: Date { lock.withLock { heard } }

    func receive() async throws -> [String: Any] {
        let message = try await task.receive()
        lock.withLock { heard = Date() }
        switch message {
        case let .string(text):
            guard let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { throw Closed() }
            return object
        case .data:
            throw Closed()
        @unknown default:
            throw Closed()
        }
    }

    func send(_ message: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: message)
        try await task.send(.string(String(decoding: data, as: UTF8.self)))
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
