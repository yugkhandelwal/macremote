import Foundation

/// A folder the owner chose to share with paired phones.
struct SharedFolder: Codable, Equatable {
    /// Stable, opaque id the phone uses instead of a path.
    let id: String
    let name: String
    let path: String
    /// The whole disk, shared on purpose. Phones and the Mac window show a warning while it is.
    var wholeMac: Bool? = nil
    var isWholeMac: Bool { wholeMac == true }
}

/// The folders phones may see, and the only place file paths from a phone are turned into real paths.
///
/// A phone never sends a path string. It sends a folder id plus a list of names, one per level. Each name
/// is checked on its own, the result is resolved with symlinks followed, and it must still be inside the
/// shared folder's own resolved path. Hidden items (names starting with ".") are neither listed nor reachable.
final class SharedFolders: @unchecked Sendable {
    struct Denied: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private let lock = NSLock()
    private var folders: [SharedFolder]
    private let file: URL?

    /// `file` is where the list is kept; nil keeps it in memory only (tests).
    init(file: URL?) {
        self.file = file
        folders = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([SharedFolder].self, from: $0) } ?? []
    }

    var all: [SharedFolder] { lock.withLock { folders } }

    var sharesWholeMac: Bool { all.contains(where: \.isWholeMac) }

    /// Shares everything the signed-in user can open. Hidden files stay hidden.
    @discardableResult
    func addWholeMac() throws -> SharedFolder {
        let folder = SharedFolder(id: Data.random(9).base64url, name: "Whole Mac", path: "/", wholeMac: true)
        try lock.withLock {
            guard !folders.contains(where: \.isWholeMac) else { throw Denied("The whole Mac is already shared") }
            folders.append(folder)
            try save()
        }
        return folder
    }

    @discardableResult
    func add(_ url: URL) throws -> SharedFolder {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw Denied("That isn't a folder")
        }
        guard resolved.path != "/" else { throw Denied("To share everything, use Share Whole Mac instead.") }
        let folder = SharedFolder(id: Data.random(9).base64url, name: resolved.lastPathComponent, path: resolved.path)
        try lock.withLock {
            guard !folders.contains(where: { $0.path == folder.path }) else { throw Denied("That folder is already shared") }
            folders.append(folder)
            try save()
        }
        return folder
    }

    func remove(id: String) throws {
        try lock.withLock {
            folders.removeAll { $0.id == id }
            try save()
        }
    }

    private func save() throws {
        guard let file else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(folders).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Checks one name from the phone. Rejects anything that could change level or hide.
    static func isAllowedName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 255 && !name.hasPrefix(".")
            && !name.contains("/") && !name.contains(":") && !name.contains("\0")
            && !name.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    /// Turns a folder id and names into a real URL inside that shared folder, or throws.
    /// With `mustExist` false, the last name may be new (an upload); everything above it must exist.
    func resolve(folder id: String, names: [String], mustExist: Bool = true) throws -> (folder: SharedFolder, url: URL) {
        guard let folder = all.first(where: { $0.id == id }) else { throw Denied("That folder is no longer shared") }
        guard names.count <= 64, names.allSatisfy(Self.isAllowedName) else { throw Denied("That name isn't allowed") }
        let root = URL(fileURLWithPath: folder.path, isDirectory: true).resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: root.path) else { throw Denied("The shared folder is missing on the Mac") }
        let parentNames = mustExist ? names : Array(names.dropLast())
        var url = root
        for name in parentNames { url.append(path: name) }
        // Follow symlinks, then require the result to still be inside the shared folder.
        let resolved = url.resolvingSymlinksInPath()
        guard Self.isInside(resolved, root: root) else { throw Denied("That item is outside the shared folder") }
        guard FileManager.default.fileExists(atPath: resolved.path) else { throw Denied("That item no longer exists") }
        if mustExist { return (folder, resolved) }
        guard let last = names.last else { throw Denied("A file name is needed") }
        let target = resolved.appending(path: last)
        // A new name must not already be a link pointing somewhere else.
        if let type = try? FileManager.default.attributesOfItem(atPath: target.path)[.type] as? FileAttributeType,
           type == .typeSymbolicLink {
            throw Denied("That name is a link on the Mac")
        }
        return (folder, target)
    }

    static func isInside(_ url: URL, root: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let base = root.standardizedFileURL.path
        return path == base || path.hasPrefix(base.hasSuffix("/") ? base : base + "/")
    }

    struct Entry: Equatable {
        let name: String
        let isFolder: Bool
        let size: Int64
        let modified: Date
    }

    static let maxListed = 10_000

    func list(folder id: String, names: [String]) throws -> [Entry] { try listing(folder: id, names: names).entries }

    /// Lists a folder's visible regular files and folders. Links that lead outside the shared folder are left out.
    /// Very long folders stop at `maxListed` by name; `total` says how many items there really are.
    func listing(folder id: String, names: [String]) throws -> (entries: [Entry], total: Int) {
        let (folder, url) = try resolve(folder: id, names: names)
        let root = URL(fileURLWithPath: folder.path).resolvingSymlinksInPath()
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
            .filter { Self.isAllowedName($0.lastPathComponent) }
        let shown = items.count <= Self.maxListed ? items
            : Array(items.sorted { $0.lastPathComponent.localizedLowercase < $1.lastPathComponent.localizedLowercase }.prefix(Self.maxListed))
        var entries: [Entry] = []
        for item in shown {
            let target = item.resolvingSymlinksInPath()
            guard Self.isInside(target, root: root),
                  let values = try? target.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isDirectory == true {
                entries.append(Entry(name: item.lastPathComponent, isFolder: true, size: 0, modified: values.contentModificationDate ?? .distantPast))
            } else if values.isRegularFile == true {
                entries.append(Entry(name: item.lastPathComponent, isFolder: false, size: Int64(values.fileSize ?? 0),
                                     modified: values.contentModificationDate ?? .distantPast))
            }
        }
        entries.sort { ($0.isFolder ? 0 : 1, $0.name.localizedLowercase) < ($1.isFolder ? 0 : 1, $1.name.localizedLowercase) }
        return (entries, items.count > Self.maxListed ? items.count : entries.count)
    }
}
