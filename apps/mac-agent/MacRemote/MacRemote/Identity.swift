import CryptoKit
import Security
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
    static func pairCode(_ macId: String, _ phoneKey: String) -> String { "macremote-code\n\(macId)\n\(phoneKey)" }
    static func hello(_ macId: String, _ phoneKey: String, nonce: String, time: Int64) -> String {
        "macremote-hello\n\(macId)\n\(phoneKey)\n\(nonce)\n\(time)"
    }
    static func offer(_ macId: String, phoneNonce: String, macNonce: String, sdp: String) -> String {
        "macremote-offer\n\(macId)\n\(phoneNonce)\n\(macNonce)\n\(sdp)"
    }
    /// The offer together with the TURN servers it hands the phone, so nobody between can swap them.
    /// `ice` is single-line JSON; the SDP comes last because it has line breaks of its own.
    static func offerWithIce(_ macId: String, phoneNonce: String, macNonce: String, ice: String, sdp: String) -> String {
        "macremote-offer-ice\n\(macId)\n\(phoneNonce)\n\(macNonce)\n\(ice)\n\(sdp)"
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

    /// Checks a pairing proof in constant time.
    static func validHMAC(_ proof: String, secret: Data, text: String) -> Bool {
        guard let given = Data(base64url: proof) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(given, authenticating: Data(text.utf8), using: SymmetricKey(data: secret))
    }

    /// The six digits both screens show while pairing, so the owner can see the request came from their phone.
    static func pairCode(secret: Data, macId: String, phoneKey: String) -> String {
        let mac = Data(HMAC<SHA256>.authenticationCode(for: Data(Signed.pairCode(macId, phoneKey).utf8), using: SymmetricKey(data: secret)))
        let number = mac.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 1_000_000
        return String(format: "%06u", number)
    }

    /// A phone's name, made safe to show and to write to the log.
    static func cleanName(_ raw: String?) -> String {
        let kept = (raw ?? "").unicodeScalars.map { $0.properties.generalCategory.isControlOrFormat ? " " : Character($0) }
        let name = String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.isEmpty ? "Phone" : String(name.prefix(40))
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
///
/// On Macs with a Secure Enclave (Apple silicon, and Intel Macs with a T2 chip) the key is made inside it and
/// can't be copied off this Mac; the file `identity.se` holds only a reference that works on this Mac alone.
/// This needs no keychain access, so macOS never asks for the login password. Other Macs keep the key in a
/// private file. Older versions kept it in the login keychain, which asked for the password after every update.
struct MacIdentity {
    let publicKeyData: Data
    private let signer: (Data) throws -> P256.Signing.ECDSASignature
    /// True when this launch replaced an older key with a Secure Enclave one; phones must pair again.
    let isNew: Bool

    private static let enclaveFile = "identity.se"
    private static let plainFile = "identity.key"

    static func loadOrCreate() throws -> MacIdentity {
        if let blob = Storage.read(enclaveFile), let key = try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob) {
            return MacIdentity(enclave: key, isNew: false)
        }
        if SecureEnclave.isAvailable, let key = try? SecureEnclave.P256.Signing.PrivateKey() {
            try Storage.write(key.dataRepresentation, to: enclaveFile)
            let hadOldKey = Storage.read(plainFile) != nil || Keychain.hasItem(account: "identity")
            if hadOldKey {
                // Phones were paired with the old key, so they can't reach this Mac any more. Keep their list
                // aside instead of showing phones that will never connect.
                try? FileManager.default.removeItem(at: Storage.folder.appending(path: plainFile))
                if let phones = Storage.read("paired-phones.json") {
                    try? Storage.write(phones, to: "paired-phones-before-secure-enclave.json")
                    try? FileManager.default.removeItem(at: Storage.folder.appending(path: "paired-phones.json"))
                }
            }
            return MacIdentity(enclave: key, isNew: hadOldKey)
        }
        // No Secure Enclave: a private file readable only by this user. An older key in the keychain moves
        // there once (macOS may ask for the password that one time) so it never asks again.
        if let raw = Storage.read(plainFile), let key = try? P256.Signing.PrivateKey(rawRepresentation: raw) {
            return MacIdentity(plain: key)
        }
        let key = Keychain.read(account: "identity").flatMap { try? P256.Signing.PrivateKey(rawRepresentation: $0) } ?? P256.Signing.PrivateKey()
        try Storage.write(key.rawRepresentation, to: plainFile)
        return MacIdentity(plain: key)
    }

    private init(enclave key: SecureEnclave.P256.Signing.PrivateKey, isNew: Bool) {
        publicKeyData = key.publicKey.x963Representation
        signer = { try key.signature(for: $0) }
        self.isNew = isNew
    }

    private init(plain key: P256.Signing.PrivateKey) {
        publicKeyData = key.publicKey.x963Representation
        signer = { try key.signature(for: $0) }
        isNew = false
    }

    var publicKey: String { publicKeyData.base64url }
    var macId: String { DeviceKey.id(for: publicKeyData) }

    func sign(_ text: String) throws -> String {
        try signer(Data(text.utf8)).rawRepresentation.base64url
    }
}

/// The login keychain, where versions before the Secure Enclave kept this Mac's key.
enum Keychain {
    private static let service = ProcessInfo.processInfo.environment["MACREMOTE_SHARE_TEST"] == "1"
        ? "com.yugkhandelwal.MacRemote.test" : "com.yugkhandelwal.MacRemote"

    /// Whether the old item exists. Asks only for its attributes, which never needs the password.
    static func hasItem(account: String) -> Bool {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
            kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitOne
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    static func read(account: String) -> Data? {
        var result: CFTypeRef?
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
            kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne
        ]
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}

private extension Unicode.GeneralCategory {
    var isControlOrFormat: Bool { self == .control || self == .format || self == .lineSeparator || self == .paragraphSeparator }
}

struct PairedPhone: Codable, Equatable {
    let id: String
    var name: String
    let publicKey: String
    var control: Bool
    let pairedAt: Date
    /// When it last connected. Missing in lists saved by versions before 0.9.
    var lastConnected: Date? = nil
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

    /// Replaces a phone's details, keeping its place in the list.
    func update(_ phone: PairedPhone) throws {
        guard let index = phones.firstIndex(where: { $0.id == phone.id }) else { return }
        phones[index] = phone
        try save()
    }

    func noteConnected(id: String) throws {
        guard var phone = phones.first(where: { $0.id == id }) else { return }
        phone.lastConnected = Date()
        try update(phone)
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
