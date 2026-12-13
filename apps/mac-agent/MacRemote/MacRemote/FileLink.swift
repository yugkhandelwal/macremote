import CryptoKit
import Foundation
import WebRTC

/// Serves the phone's file requests on the `files` data channel: listing shared folders, sending files
/// to the phone and receiving uploads. Every path goes through `SharedFolders.resolve`.
///
/// Text messages are JSON requests and replies. File bytes travel as binary messages that start with the
/// transfer's 4-byte id (big-endian), so several transfers can share the channel.
final class FileLink: NSObject, RTCDataChannelDelegate, @unchecked Sendable {
    static let chunkSize = 64 * 1024
    static let maxUploadBytes: Int64 = 4 * 1024 * 1024 * 1024
    private static let maxTransfers = 4
    private static let sendBufferLimit: UInt64 = 4 * 1024 * 1024

    private let folders: SharedFolders
    /// Called for each request or chunk, so the session knows the phone is in use.
    var onActivity: (() -> Void)?
    /// One line per finished, refused or failed transfer, for the activity log. Never file contents.
    var onEvent: ((String) -> Void)?

    private let queue = DispatchQueue(label: "MacRemote.files")
    private var channel: RTCDataChannel?
    private var downloads: [UInt32: Download] = [:]
    private var uploads: [UInt32: Upload] = [:]

    private final class Download: @unchecked Sendable {
        let lock = NSLock()
        var cancelled = false
    }

    private struct Upload {
        let target: URL
        let temp: URL
        let handle: FileHandle
        let size: Int64
        let replace: Bool
        let label: String
        var received: Int64 = 0
        var hash = SHA256()
    }

    init(folders: SharedFolders) {
        self.folders = folders
    }

    /// True while a file is moving, so an idle timeout doesn't cut it off.
    /// A transfer that hasn't moved for this long no longer counts: the phone has stalled or gone.
    private static let stallLimit: TimeInterval = 120
    private var lastProgress = Date()
    var isBusy: Bool {
        queue.sync { (!downloads.isEmpty || !uploads.isEmpty) && Date().timeIntervalSince(lastProgress) < Self.stallLimit }
    }

    // MARK: Channel

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        switch channel.readyState {
        case .open:
            queue.async { self.channel = channel }
        case .closing, .closed:
            queue.async { self.stopAll() }
        default:
            break
        }
    }

    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let data = buffer.data
        let binary = buffer.isBinary
        queue.async {
            self.channel = channel
            self.lastProgress = Date()
            self.onActivity?()
            if binary { self.receiveChunk(data) } else if data.count < 16_384 { self.handle(data) }
        }
    }

    /// Ends every transfer and removes unfinished uploads.
    func stopAll() {
        dispatchPrecondition(condition: .onQueue(queue))
        for download in downloads.values { download.lock.withLock { download.cancelled = true } }
        downloads.removeAll()
        for upload in uploads.values { discard(upload) }
        uploads.removeAll()
        channel = nil
    }

    private func send(_ message: [String: Any]) {
        guard let json = try? JSONSerialization.data(withJSONObject: message) else { return }
        channel?.sendData(RTCDataBuffer(data: json, isBinary: false))
    }

    private func fail(_ id: UInt32, _ message: String) {
        send(["t": "error", "id": id, "error": message])
    }

    // MARK: Requests

    private func handle(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = message["t"] as? String,
              let number = message["id"] as? NSNumber, number.int64Value >= 0, number.int64Value <= Int64(UInt32.max) else { return }
        let id = number.uint32Value
        let folderId = message["folder"] as? String ?? ""
        let names = message["path"] as? [String] ?? []
        switch type {
        case "folders":
            send(["t": "folders", "id": id, "folders": folders.all.map { ["id": $0.id, "name": $0.name, "whole": $0.isWholeMac] }])
        case "list":
            do {
                let entries = try folders.list(folder: folderId, names: names)
                send(["t": "list", "id": id, "entries": entries.map {
                    ["n": $0.name, "d": $0.isFolder, "s": $0.size, "m": Int($0.modified.timeIntervalSince1970)]
                }])
            } catch {
                fail(id, error.localizedDescription)
            }
        case "get":
            startDownload(id, folderId: folderId, names: names)
        case "put":
            startUpload(id, folderId: folderId, names: names, message: message)
        case "end":
            finishUpload(id, sha256: message["sha256"] as? String)
        case "cancel":
            if let download = downloads.removeValue(forKey: id) { download.lock.withLock { download.cancelled = true } }
            if let upload = uploads.removeValue(forKey: id) { discard(upload) }
        default:
            break
        }
    }

    private var transferCount: Int { downloads.count + uploads.count }

    // MARK: Mac → phone

    private func startDownload(_ id: UInt32, folderId: String, names: [String]) {
        guard downloads[id] == nil, uploads[id] == nil else { return }
        guard transferCount < Self.maxTransfers else { return fail(id, "Too many files at once. Wait for one to finish.") }
        let url: URL
        let label: String
        do {
            let resolved = try folders.resolve(folder: folderId, names: names)
            url = resolved.url
            label = "“\(url.lastPathComponent)” from \(resolved.folder.name)"
        } catch {
            return fail(id, error.localizedDescription)
        }
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values?.isRegularFile == true, let size = values?.fileSize else { return fail(id, "Only files can be downloaded") }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return fail(id, "The Mac couldn't open that file") }
        let download = Download()
        downloads[id] = download
        send(["t": "file", "id": id, "name": url.lastPathComponent, "size": size])
        // Read and send off the queue, so cancel and other requests are handled meanwhile.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { try? handle.close() }
            var hash = SHA256()
            var sent = 0
            var prefix = id.bigEndian
            let header = Data(bytes: &prefix, count: 4)
            while true {
                if download.lock.withLock({ download.cancelled }) { return }
                guard let self, let channel = self.queue.sync(execute: { self.channel }) else { return }
                if channel.bufferedAmount > Self.sendBufferLimit {
                    Thread.sleep(forTimeInterval: 0.005)
                    continue
                }
                let chunk: Data
                do {
                    chunk = try handle.read(upToCount: Self.chunkSize) ?? Data()
                } catch {
                    self.queue.async {
                        if self.downloads.removeValue(forKey: id) != nil { self.fail(id, "The Mac couldn't read that file") }
                    }
                    return
                }
                if chunk.isEmpty { break }
                hash.update(data: chunk)
                sent += chunk.count
                channel.sendData(RTCDataBuffer(data: header + chunk, isBinary: true))
                self.queue.async { self.lastProgress = Date() }
                self.onActivity?()
            }
            let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
            self?.queue.async {
                guard let self, self.downloads.removeValue(forKey: id) != nil else { return }
                self.send(["t": "done", "id": id, "size": sent, "sha256": digest])
                self.onEvent?("Sent \(label) to the phone (\(Self.describe(Int64(sent))))")
            }
        }
    }

    // MARK: Phone → Mac

    private func startUpload(_ id: UInt32, folderId: String, names: [String], message: [String: Any]) {
        guard downloads[id] == nil, uploads[id] == nil else { return }
        guard transferCount < Self.maxTransfers else { return fail(id, "Too many files at once. Wait for one to finish.") }
        guard let name = message["name"] as? String, let size = (message["size"] as? NSNumber)?.int64Value, size >= 0 else {
            return fail(id, "Missing file details")
        }
        guard size <= Self.maxUploadBytes else { return fail(id, "Files over 4 GB can't be sent to the Mac") }
        let replace = message["replace"] as? Bool == true
        let target: URL
        let label: String
        do {
            let resolved = try folders.resolve(folder: folderId, names: names + [name], mustExist: false)
            target = resolved.url
            label = "“\(name)” in \(resolved.folder.name)"
        } catch {
            return fail(id, error.localizedDescription)
        }
        let directory = target.deletingLastPathComponent()
        if let free = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, free < size + 100_000_000 {
            return fail(id, "Not enough space on the Mac")
        }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isFolder) {
            if isFolder.boolValue { return fail(id, "A folder with that name already exists") }
            // Ask the phone first; it resends with `replace` if the owner agrees.
            if !replace { return send(["t": "exists", "id": id]) }
        }
        // Write to a hidden file beside the target, then move it into place once complete and checked.
        let temp = directory.appending(path: ".macremote-\(UUID().uuidString).part")
        guard FileManager.default.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let handle = try? FileHandle(forWritingTo: temp) else {
            return fail(id, "The Mac couldn't save in that folder")
        }
        uploads[id] = Upload(target: target, temp: temp, handle: handle, size: size, replace: replace, label: label)
        send(["t": "ready", "id": id])
    }

    private func receiveChunk(_ data: Data) {
        guard data.count > 4 else { return }
        let id = data.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard var upload = uploads[id] else { return }
        let chunk = data.dropFirst(4)
        upload.received += Int64(chunk.count)
        guard upload.received <= upload.size else {
            uploads[id] = nil
            discard(upload)
            return fail(id, "The phone sent more than it said it would")
        }
        do {
            try upload.handle.write(contentsOf: chunk)
        } catch {
            uploads[id] = nil
            discard(upload)
            return fail(id, "The Mac couldn't save the file (\(error.localizedDescription))")
        }
        upload.hash.update(data: chunk)
        uploads[id] = upload
    }

    private func finishUpload(_ id: UInt32, sha256: String?) {
        guard let upload = uploads.removeValue(forKey: id) else { return }
        try? upload.handle.close()
        let digest = upload.hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard upload.received == upload.size else {
            discard(upload)
            return fail(id, "The file arrived incomplete")
        }
        if let sha256, sha256 != digest {
            discard(upload)
            onEvent?("Refused \(upload.label) from the phone: checksum mismatch")
            return fail(id, "The file was damaged on the way")
        }
        do {
            if FileManager.default.fileExists(atPath: upload.target.path) {
                guard upload.replace else {
                    discard(upload)
                    return send(["t": "exists", "id": id])
                }
                _ = try FileManager.default.replaceItemAt(upload.target, withItemAt: upload.temp)
            } else {
                try FileManager.default.moveItem(at: upload.temp, to: upload.target)
            }
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: upload.target.path)
            send(["t": "saved", "id": id, "name": upload.target.lastPathComponent])
            onEvent?("Saved \(upload.label) from the phone (\(Self.describe(upload.size)))\(upload.replace ? ", replacing the old one" : "")")
        } catch {
            discard(upload)
            fail(id, "The Mac couldn't save the file (\(error.localizedDescription))")
        }
    }

    private func discard(_ upload: Upload) {
        try? upload.handle.close()
        try? FileManager.default.removeItem(at: upload.temp)
    }

    static func describe(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
