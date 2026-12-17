import CryptoKit
import Foundation

/// Sends a notification to a phone whose app is closed, through the push service its browser chose.
/// The text is encrypted for that phone (RFC 8291), so neither the push service nor anyone between can read it.
struct PushTarget {
    let endpoint: URL
    let phoneKey: Data
    let secret: Data
    /// Made by the phone, and good only for notifying that phone. It signs the request, as the push service requires.
    let signer: P256.Signing.PrivateKey

    /// The push services browsers use. Anything else is refused, so a phone can't make this Mac call other addresses.
    private static let services = ["web.push.apple.com", "fcm.googleapis.com", "updates.push.services.mozilla.com"]

    init?(_ message: [String: Any]?) {
        guard let message, let text = message["endpoint"] as? String, text.count < 2048, let url = URL(string: text),
              url.scheme == "https", url.user == nil, url.port == nil, let host = url.host, Self.services.contains(host),
              let phoneKey = (message["p256dh"] as? String).flatMap(Data.init(base64url:)), phoneKey.count == 65,
              let secret = (message["auth"] as? String).flatMap(Data.init(base64url:)), secret.count == 16,
              let raw = (message["key"] as? String).flatMap(Data.init(base64url:)),
              let signer = try? P256.Signing.PrivateKey(rawRepresentation: raw) else { return nil }
        endpoint = url
        self.phoneKey = phoneKey
        self.secret = secret
        self.signer = signer
    }

    /// `contact` is the address push services ask senders to give; Apple refuses requests without one.
    func request(title: String, body: String, contact: String) throws -> URLRequest {
        let text = try JSONSerialization.data(withJSONObject: ["title": title, "body": body])
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = try Self.encrypt(text, phoneKey: phoneKey, secret: secret, sender: P256.KeyAgreement.PrivateKey(), salt: .random(16))
        request.setValue("aes128gcm", forHTTPHeaderField: "Content-Encoding")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue("86400", forHTTPHeaderField: "TTL")
        request.setValue("high", forHTTPHeaderField: "Urgency")
        request.setValue("vapid t=\(try token(contact: contact)), k=\(signer.publicKey.x963Representation.base64url)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func token(contact: String) throws -> String {
        let header = try JSONSerialization.data(withJSONObject: ["typ": "JWT", "alg": "ES256"])
        let claims = try JSONSerialization.data(withJSONObject: [
            "aud": "https://\(endpoint.host!)", "exp": Int(Date().timeIntervalSince1970) + 12 * 3600, "sub": contact
        ] as [String: Any])
        let signed = "\(header.base64url).\(claims.base64url)"
        return "\(signed).\(try signer.signature(for: Data(signed.utf8)).rawRepresentation.base64url)"
    }

    static func encrypt(_ text: Data, phoneKey: Data, secret: Data, sender: P256.KeyAgreement.PrivateKey, salt: Data) throws -> Data {
        let mine = sender.publicKey.x963Representation
        let shared = try sender.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: phoneKey))
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: secret, sharedInfo: Data("WebPush: info\0".utf8) + phoneKey + mine, outputByteCount: 32)
        let content = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, salt: salt, info: Data("Content-Encoding: aes128gcm\0".utf8), outputByteCount: 16)
        let nonce = HKDF<SHA256>.deriveKey(inputKeyMaterial: key, salt: salt, info: Data("Content-Encoding: nonce\0".utf8), outputByteCount: 12)
        // The final 2 marks the last (here, only) record.
        let box = try AES.GCM.seal(text + [2], using: content, nonce: AES.GCM.Nonce(data: nonce.withUnsafeBytes { Data($0) }))
        return salt + [0, 0, 16, 0, UInt8(mine.count)] + mine + box.ciphertext + box.tag
    }

    /// Returns whether the push service took it.
    func send(title: String, body: String, contact: String) async -> Bool {
        guard let request = try? request(title: title, body: body, contact: contact),
              let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
