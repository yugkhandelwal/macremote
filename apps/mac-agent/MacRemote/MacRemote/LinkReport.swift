import Foundation

/// What the owner can learn about a session's connection afterwards: the route it took and where its delay came from.
enum LinkReport {
    /// True when the two ends are on the same network. The phone's address is often known only from its packets
    /// ("prflx"), because Safari doesn't give out its own, so the kind of address alone doesn't say.
    static func isLocal(mac: (type: String, address: String), phone: (type: String, address: String)) -> Bool {
        let direct = ["host", "prflx"]
        guard direct.contains(mac.type), direct.contains(phone.type) else { return false }
        if isPrivate(phone.address) { return true }
        // Every device has a public address with IPv6; those on one network share its first half.
        if let a = network(mac.address), let b = network(phone.address) { return a == b }
        return mac.type == "host" && phone.type == "host"
    }

    static func isPrivate(_ address: String) -> Bool {
        var four = in_addr()
        if inet_pton(AF_INET, address, &four) == 1 {
            let value = UInt32(bigEndian: four.s_addr)
            return value >> 24 == 10 || value >> 20 == 0xAC1 || value >> 16 == 0xC0A8 || value >> 16 == 0xA9FE || value >> 24 == 127
        }
        guard let six = bytes(address) else { return false }
        return six[0] & 0xFE == 0xFC || (six[0] == 0xFE && six[1] & 0xC0 == 0x80) || six == [UInt8](repeating: 0, count: 15) + [1]
    }

    private static func network(_ address: String) -> [UInt8]? { bytes(address).map { Array($0.prefix(8)) } }

    private static func bytes(_ address: String) -> [UInt8]? {
        var six = in6_addr()
        let plain = address.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).split(separator: "%").first.map(String.init) ?? ""
        guard inet_pton(AF_INET6, plain, &six) == 1 else { return nil }
        return withUnsafeBytes(of: six) { Array($0) }
    }

    /// Numbers gathered during a session, and their middle and near-worst values in a line for the activity log.
    struct Delays {
        private static let names = [("encodeMs", "Mac encoding"), ("rttMs", "network round trip"), ("bufferMs", "phone waiting"), ("decodeMs", "phone decoding")]
        private static let most = 2000
        private var values: [String: [Int]] = [:]
        private var size = ""

        mutating func add(_ numbers: [String: Any]) {
            for (key, _) in Self.names + [("fps", "")] {
                guard let value = (numbers[key] as? NSNumber)?.doubleValue, value >= 0, value < 60_000, values[key, default: []].count < Self.most else { continue }
                values[key, default: []].append(Int(value))
            }
            if let width = (numbers["width"] as? NSNumber)?.intValue, let height = (numbers["height"] as? NSNumber)?.intValue { size = "\(width) × \(height)" }
        }

        /// Nil until the phone has sent its numbers.
        var line: String? {
            guard let frames = middle("fps") else { return nil }
            let parts = Self.names.compactMap { key, name in
                middle(key).map { "\(name) \($0) ms (at worst \(values[key]!.sorted()[values[key]!.count * 9 / 10]))" }
            }
            return "\(parts.joined(separator: ", ")); \(frames) frames a second, last at \(size)"
        }

        private func middle(_ key: String) -> Int? { values[key].flatMap { $0.isEmpty ? nil : $0.sorted()[$0.count / 2] } }
    }
}
