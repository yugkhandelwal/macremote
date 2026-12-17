import CryptoKit
import Foundation
@preconcurrency import Security

/// Finds, checks and installs newer versions from MacRemote's releases on GitHub.
///
/// A download is used only if it's signed with the same certificate as the running app, which is also what lets
/// macOS keep the app's permissions. Nothing is replaced until the new copy has passed every check.
struct Updater: Sendable {
    struct Release: Equatable, Sendable {
        let version: String
        let download: URL
        let size: Int
        let sha256: String?
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static let releases = URL(string: "https://api.github.com/repos/yugkhandelwal/macremote/releases/latest")!
    private static let maxBytes = 200_000_000

    var feed = releases
    var app = Bundle.main.bundleURL
    var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    /// What the new app's signature must satisfy. Nil uses the running app's own.
    var requirement: SecRequirement?
    var trusts: @Sendable (URL) -> Bool = { $0.scheme == "https" && $0.host == "github.com" }

    /// Whether `a` is a later version than `b`, number by number: 0.10 is later than 0.9.
    static func isNewer(_ a: String, than b: String) -> Bool {
        func numbers(_ text: String) -> [Int] { text.split(separator: ".").map { Int($0) ?? 0 } }
        let (x, y) = (numbers(a), numbers(b))
        for index in 0..<max(x.count, y.count) {
            let (p, q) = (index < x.count ? x[index] : 0, index < y.count ? y[index] : 0)
            if p != q { return p > q }
        }
        return false
    }

    static func parse(_ data: Data) throws -> Release {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = body["tag_name"] as? String,
              let asset = (body["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "MacRemote.dmg" }),
              let link = (asset["browser_download_url"] as? String).flatMap(URL.init), let size = asset["size"] as? Int else {
            throw Failure("The latest release has no download yet.")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.wholeMatch(of: /\d+(\.\d+){1,3}/) != nil else { throw Failure("The latest release has an unknown version number.") }
        let digest = (asset["digest"] as? String).flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil }
        return Release(version: version, download: link, size: size, sha256: digest)
    }

    /// The latest release, or nil when this is it.
    func check() async throws -> Release? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacRemote", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure("GitHub didn't answer as expected. Try again later.") }
        let release = try Self.parse(data)
        return Self.isNewer(release.version, than: version) ? release : nil
    }

    /// Downloads, checks and puts the new app in place of this one. The running copy keeps working until it's reopened.
    func install(_ release: Release) async throws {
        guard trusts(release.download), release.size <= Self.maxBytes else { throw Failure("The download isn't where MacRemote's releases are kept.") }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path), app.pathExtension == "app",
              !app.path.contains("/AppTranslocation/") else {
            throw Failure("Move MacRemote to your Applications folder first.")
        }
        let requirement = try self.requirement ?? Self.ownRequirement()
        let work = FileManager.default.temporaryDirectory.appending(path: "macremote-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: work) }

        let (file, response) = try await URLSession.shared.download(from: release.download)
        let image = work.appending(path: "MacRemote.dmg")
        try FileManager.default.moveItem(at: file, to: image)
        let size = (try? image.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard (response as? HTTPURLResponse)?.statusCode == 200, size == release.size else { throw Failure("The download didn't finish. Try again.") }
        if let expected = release.sha256 {
            let digest = SHA256.hash(data: try Data(contentsOf: image, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard digest == expected else { throw Failure("The download was damaged. Try again.") }
        }

        let mount = work.appending(path: "disk")
        try Self.run("/usr/bin/hdiutil", ["attach", "-quiet", "-nobrowse", "-readonly", "-mountpoint", mount.path, image.path])
        defer { try? Self.run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path]) }
        // Beside the app, so putting it in place is a single move on the same disk.
        let staged = app.deletingLastPathComponent().appending(path: ".MacRemote.updating-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: staged) }
        try Self.run("/usr/bin/ditto", [mount.appending(path: "MacRemote.app").path, staged.path])
        try Self.verify(staged, requirement)
        let found = NSDictionary(contentsOf: staged.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String ?? "0"
        guard found == release.version, Self.isNewer(found, than: version) else { throw Failure("The download isn't the version it says it is.") }
        _ = try FileManager.default.replaceItemAt(app, withItemAt: staged)
    }

    static func verify(_ app: URL, _ requirement: SecRequirement) throws {
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw Failure("The new version isn't signed by the same maker as this one, so it wasn't installed.")
        }
    }

    private static func ownRequirement() throws -> SecRequirement {
        var me: SecCode?
        var still: SecStaticCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &still) == errSecSuccess, let still,
              SecCodeCopyDesignatedRequirement(still, [], &requirement) == errSecSuccess, let requirement else {
            throw Failure("This copy of MacRemote isn't signed, so it can't check an update.")
        }
        return requirement
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("The download couldn't be opened.") }
    }
}
