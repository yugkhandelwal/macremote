import CryptoKit
import Foundation

extension Data {
    init?(base64url text: String) {
        guard text.range(of: "^[A-Za-z0-9_-]*$", options: .regularExpression) != nil else { return nil }
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }

    var base64url: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func random(_ count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max) })
    }
}

/// Text that each side signs. The phone builds identical strings (apps/phone-web/public/identity.js).
enum Signed {
    static func room(_ macId: String, _ nonce: String) -> String { "macremote-room\n\(macId)\n\(nonce)" }
    static func pairProof(_ macId: String, _ phoneKey: String) -> String { "macremote-pair\n\(macId)\n\(phoneKey)" }
    static func paired(_ macId: String, _ phoneKey: String) -> String { "macremote-paired\n\(macId)\n\(phoneKey)" }
    static func offer(_ macId: String, phoneNonce: String, macNonce: String, sdp: String) -> String {
        "macremote-offer\n\(macId)\n\(phoneNonce)\n\(macNonce)\n\(sdp)"
    }
    static func answer(_ macId: String, macNonce: String, phoneNonce: String, sdp: String) -> String {
        "macremote-answer\n\(macId)\n\(macNonce)\n\(phoneNonce)\n\(sdp)"
    }
}

enum DeviceKey {
    /// A device ID is the start of the SHA-256 of its public key, as the relay checks.
    static func id(for publicKey: Data) -> String {
        String(Data(SHA256.hash(data: publicKey)).base64url.prefix(22))
    }

    static func verify(publicKey: String, text: String, signature: String) -> Bool {
        guard let raw = Data(base64url: publicKey), let signatureData = Data(base64url: signature),
              let key = try? P256.Signing.PublicKey(x963Representation: raw),
              let signature = try? P256.Signing.ECDSASignature(rawRepresentation: signatureData) else { return false }
        return key.isValidSignature(signature, for: Data(text.utf8))
    }

    static func hmac(secret: Data, text: String) -> String {
        Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: secret))).base64url
    }
}

/// Where MacRemote keeps its key and paired phones: ~/Library/Application Support/MacRemote, readable by this user only.
enum Storage {
    static let folder: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            // Test mode keeps its own identity and paired phones, apart from the real ones.
            .appending(path: ProcessInfo.processInfo.environment["MACREMOTE_SHARE_TEST"] == "1" ? "MacRemote-Test" : "MacRemote",
                       directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }()

    static func write(_ data: Data, to name: String) throws {
        let url = folder.appending(path: name)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func read(_ name: String) -> Data? {
        try? Data(contentsOf: folder.appending(path: name))
    }
}

/// This Mac's long-lived signing key. It never leaves the Mac.
struct MacIdentity {
    let key: P256.Signing.PrivateKey

    static func loadOrCreate() throws -> MacIdentity {
        if let raw = Storage.read("identity.key"), let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) {
            return MacIdentity(key: key)
        }
        let key = P256.Signing.PrivateKey()
        try Storage.write(key.rawRepresentation, to: "identity.key")
        return MacIdentity(key: key)
    }

    var publicKey: String { key.publicKey.x963Representation.base64url }
    var macId: String { DeviceKey.id(for: key.publicKey.x963Representation) }

    func sign(_ text: String) throws -> String {
        try key.signature(for: Data(text.utf8)).rawRepresentation.base64url
    }
}

struct PairedPhone: Codable, Equatable {
    let id: String
    let name: String
    let publicKey: String
    let control: Bool
    let pairedAt: Date
}

/// Phones the owner has approved. Removing one stops it connecting again.
final class PairedPhones {
    private(set) var phones: [PairedPhone]

    init() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        phones = Storage.read("paired-phones.json").flatMap { try? decoder.decode([PairedPhone].self, from: $0) } ?? []
    }

    func phone(withKey publicKey: String) -> PairedPhone? {
        guard let raw = Data(base64url: publicKey) else { return nil }
        let id = DeviceKey.id(for: raw)
        return phones.first { $0.id == id && $0.publicKey == publicKey }
    }

    func add(_ phone: PairedPhone) throws {
        phones.removeAll { $0.id == phone.id }
        phones.append(phone)
        try save()
    }

    func remove(id: String) throws {
        phones.removeAll { $0.id == id }
        try save()
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try Storage.write(encoder.encode(phones), to: "paired-phones.json")
    }
}
