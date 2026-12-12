import Foundation

/// One WebSocket connection from this Mac to its room on the relay.
final class RelayClient: @unchecked Sendable {
    struct Closed: LocalizedError { var errorDescription: String? { "The relay connection closed" } }

    private let task: URLSessionWebSocketTask

    init(url: URL) {
        task = URLSession.shared.webSocketTask(with: url)
        task.maximumMessageSize = 256 * 1024
        task.resume()
    }

    func receive() async throws -> [String: Any] {
        switch try await task.receive() {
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
