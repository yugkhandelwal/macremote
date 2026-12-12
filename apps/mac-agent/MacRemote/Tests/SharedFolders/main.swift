import Foundation

// Checks that a phone can't reach anything outside a shared folder.
// Run with tools/test-mac.sh; it compiles this file with SharedFolders.swift.

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok   \(name)" : "FAIL \(name)")
    if !condition { failures += 1 }
}
func denied(_ name: String, _ body: () throws -> Any) {
    do { _ = try body(); check(false, name) } catch { check(true, name) }
}

let manager = FileManager.default
let base = manager.temporaryDirectory.appending(path: "macremote-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
let shared = base.appending(path: "Shared")
let secret = base.appending(path: "Secret")
defer { try? manager.removeItem(at: base) }
for folder in [shared.appending(path: "Sub"), secret] { try! manager.createDirectory(at: folder, withIntermediateDirectories: true) }
try! Data("hello".utf8).write(to: shared.appending(path: "Sub/note.txt"))
try! Data("private".utf8).write(to: secret.appending(path: "key.txt"))
try! Data("hidden".utf8).write(to: shared.appending(path: ".env"))
try! manager.createSymbolicLink(at: shared.appending(path: "escape"), withDestinationURL: secret)
try! manager.createSymbolicLink(at: shared.appending(path: "escape.txt"), withDestinationURL: secret.appending(path: "key.txt"))
try! manager.createSymbolicLink(at: shared.appending(path: "inside"), withDestinationURL: shared.appending(path: "Sub"))

let folders = SharedFolders(file: nil)
let folder = try! folders.add(shared)

// Names
for bad in ["", ".", "..", ".env", "a/b", "a:b", "x\0y", "line\nbreak", String(repeating: "a", count: 256)] {
    check(!SharedFolders.isAllowedName(bad), "rejects name \(bad.debugDescription.prefix(20))")
}
check(SharedFolders.isAllowedName("Report 2026 (final).pdf"), "accepts an ordinary name")

// Resolving
check((try? folders.resolve(folder: folder.id, names: ["Sub", "note.txt"]))?.url.lastPathComponent == "note.txt", "reaches a file inside")
check((try? folders.resolve(folder: folder.id, names: ["inside", "note.txt"])) != nil, "follows a link that stays inside")
denied("refuses ..") { try folders.resolve(folder: folder.id, names: ["..", "Secret", "key.txt"]) }
denied("refuses a folder link leading outside") { try folders.resolve(folder: folder.id, names: ["escape", "key.txt"]) }
denied("refuses a file link leading outside") { try folders.resolve(folder: folder.id, names: ["escape.txt"]) }
denied("refuses a hidden file") { try folders.resolve(folder: folder.id, names: [".env"]) }
denied("refuses an unknown folder id") { try folders.resolve(folder: "nope", names: ["Sub"]) }
denied("refuses a missing item") { try folders.resolve(folder: folder.id, names: ["missing.txt"]) }
denied("refuses absolute-looking names") { try folders.resolve(folder: folder.id, names: ["/etc/passwd"]) }

// Uploads
check((try? folders.resolve(folder: folder.id, names: ["Sub", "new.txt"], mustExist: false))?.url.path
      == shared.appending(path: "Sub/new.txt").path, "allows a new file name for an upload")
denied("refuses uploading over a link") { try folders.resolve(folder: folder.id, names: ["escape.txt"], mustExist: false) }
denied("refuses uploading through a link leading outside") { try folders.resolve(folder: folder.id, names: ["escape", "x.txt"], mustExist: false) }
denied("refuses uploading a hidden file") { try folders.resolve(folder: folder.id, names: [".bashrc"], mustExist: false) }

// Listing
let names = (try? folders.list(folder: folder.id, names: []))?.map(\.name) ?? []
check(names == ["inside", "Sub"], "lists only visible items inside (got \(names))")

// Sharing
denied("refuses sharing the whole disk") { try folders.add(URL(fileURLWithPath: "/")) }
denied("refuses sharing a folder twice") { try folders.add(shared) }
try! folders.remove(id: folder.id)
denied("stops access once a folder is no longer shared") { try folders.resolve(folder: folder.id, names: ["Sub"]) }

// Whole Mac
let whole = try! folders.addWholeMac()
check(folders.sharesWholeMac, "reports the whole Mac as shared")
check((try? folders.resolve(folder: whole.id, names: ["Users"])) != nil, "whole Mac reaches ordinary folders")
denied("whole Mac still refuses hidden names") { try folders.resolve(folder: whole.id, names: ["Users", ".ssh"]) }
denied("whole Mac still refuses ..") { try folders.resolve(folder: whole.id, names: ["..", "etc"]) }
denied("refuses sharing the whole Mac twice") { try folders.addWholeMac() }
try! folders.remove(id: whole.id)
check(!folders.sharesWholeMac, "stops sharing the whole Mac")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
