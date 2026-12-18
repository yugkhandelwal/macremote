import CryptoKit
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
check(Signed.offerWithIce("mac", phoneNonce: "p", macNonce: "m", ice: #"[{"urls":["turn:x"]}]"#, sdp: "v=0\r\n")
      == "macremote-offer-ice\nmac\np\nm\n[{\"urls\":[\"turn:x\"]}]\nv=0\r\n", "signs the TURN list as the phone checks it")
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

// Long folders
let many = shared.appending(path: "Many")
try! FileManager.default.createDirectory(at: many, withIntermediateDirectories: true)
for index in 0..<3000 { FileManager.default.createFile(atPath: many.appending(path: "file \(index).txt").path, contents: nil) }
let long = try! folders.listing(folder: folder.id, names: ["Many"])
check(long.entries.count == 3000 && long.total == 3000, "lists a long folder completely (got \(long.entries.count))")
try! FileManager.default.removeItem(at: many)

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

// Phone View
func lines(_ window: PretendNode) -> [String] {
    PhoneView.items(in: window).map { "\($0.kind.rawValue) \($0.name)\($0.value.isEmpty ? "" : "=\($0.value)")\($0.on == true ? " on" : "")\($0.enabled ? "" : " off")" }
}
let finder = PretendNode.window()
check(lines(finder) == [
    "section Toolbar", "button Back", "button Forward off", "menu Group", "field Search",
    "section Sidebar", "row AirDrop", "row Projects on", "row Downloads",
    "section Files", "row Launch plan.txt · Today at 09:12 · 4 KB", "row Budget.numbers · Yesterday · 212 KB", "row Photos · 12 December · Folder",
    "section ", "text 3 items, 182 GB available", "toggle Show hidden files"
], "a Finder-like window becomes controls in reading order")
_ = PhoneView.items(in: finder).first { $0.name == "Group" }?.node?.press()
check(lines(finder) == ["section Menu", "button Name", "button Kind", "button Date Modified"], "an open menu comes alone")
check(lines(PretendNode("AXWindow", "Page", [PretendNode("AXWebArea", "Example", [
    PretendNode("AXHeading", [PretendNode("AXStaticText", value: "Welcome")]),
    PretendNode("AXStaticText", value: "Read the"), PretendNode("AXLink", [PretendNode("AXStaticText", value: "full story")]),
    PretendNode("AXTextField", "Password", value: "hunter2", subrole: "AXSecureTextField", edit: true),
    PretendNode("AXButton"), PretendNode("AXButton", [PretendNode("AXStaticText", value: "Sign in")])
])])) == ["section Example", "heading Welcome", "text Read the", "link full story", "secret Password", "button Sign in"],
      "a web page keeps its links, and never sends what's in a password field")
check(lines(PretendNode("AXWindow", [PretendNode("AXButton", "chevron.right"), PretendNode("AXLink", "Home"), PretendNode("AXLink", "Home"),
                                     PretendNode("AXButton", "Version 1.2")])) == ["link Home", "button Version 1.2"],
      "symbol names and repeats are left out")
let split = PretendNode("AXWindow", [PretendNode("AXOutline", [PretendNode.row("Inbox")]), PretendNode("AXOutline", [PretendNode.row("Hello")])])
split.frame = CGRect(x: 100, y: 50, width: 1000, height: 600)
(split.children[0] as? PretendNode)?.frame = CGRect(x: 100, y: 50, width: 220, height: 600)
(split.children[1] as? PretendNode)?.frame = CGRect(x: 320, y: 50, width: 780, height: 600)
check(PhoneView.items(in: split).filter { $0.kind == .section }.map(\.part) == ["sidebar", "list"], "a sidebar is told from the main list by its place")
check(lines(PretendNode("AXWindow", [PretendNode("AXWebArea", "Shop", [PretendNode("AXList", [PretendNode("AXLink", "Shoes")]), PretendNode("AXList", [PretendNode("AXLink", "Hats")])])]))
      == ["section Shop", "link Shoes", "link Hats"], "lists inside a web page aren't parts of the window")
check(PhoneView.items(in: PretendNode.window()).filter { $0.kind == .section }.map(\.part) == ["toolbar", "sidebar", "list", "rest"], "parts of the window are named")
let wordy = String(repeating: "a", count: PhoneView.maxText + 1)
check(PhoneView.items(in: PretendNode("AXWindow", "", [PretendNode("AXTextArea", "Body", value: wordy, edit: true)])).map(\.kind) == [.text],
      "text too long to send whole can't be edited")
check(PhoneView.items(in: PretendNode("AXWindow", "", (0..<900).map { PretendNode.row("Row \($0)") })).count == PhoneView.maxItems, "long lists are cut off")

// Notifications: the example in RFC 8291, appendix A.
let sealed = try! PushTarget.encrypt(
    Data("When I grow up, I want to be a watermelon".utf8),
    phoneKey: Data(base64url: "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4")!,
    secret: Data(base64url: "BTBZMqHH6r4Tts7J_aSIgg")!,
    sender: P256.KeyAgreement.PrivateKey(rawRepresentation: Data(base64url: "yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")!),
    salt: Data(base64url: "DGv6ra1nlYgDCS1FRnbzlw")!)
check(sealed.base64url == "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN",
      "encrypts notifications as the standard's example does")
func push(_ endpoint: String) -> PushTarget? {
    PushTarget(["endpoint": endpoint, "p256dh": P256.KeyAgreement.PrivateKey().publicKey.x963Representation.base64url, "auth": Data.random(16).base64url,
                "key": P256.Signing.PrivateKey().rawRepresentation.base64url])
}
check(push("https://web.push.apple.com/abc") != nil, "accepts Apple's push service")
check(["http://web.push.apple.com/a", "https://web.push.apple.com.example.com/a", "https://localhost/a", "https://web.push.apple.com:8443/a", "https://me@web.push.apple.com/a"]
    .allSatisfy { push($0) == nil }, "refuses to send notifications anywhere else")
let request = try! push("https://web.push.apple.com/abc")!.request(title: "Done", body: "It finished", contact: "https://relay.example")
check(request.value(forHTTPHeaderField: "Authorization")!.hasPrefix("vapid t=") && request.httpBody!.count > 86, "signs notification requests")

// Tell Me When
func steps(_ goal: WatchJudge.Goal, _ pictures: [UInt8]) -> Int? {
    var judge = WatchJudge(goal: goal)
    return pictures.firstIndex { judge.add([UInt8](repeating: $0, count: 1000)) }
}
check(steps(.change, [10, 10, 12, 200, 10, 10]) == nil, "a passing flicker isn't a change")
check(steps(.change, [10, 10, 200, 200, 200]) == 3, "a change that stays counts once")
check(steps(.still, [UInt8](repeating: 9, count: 60)) == nil, "something that never moved can't finish")
check(steps(.still, [0, 60, 120, 180, 180, 180, 180, 180, 180]) == 8, "something moving has finished after ten still seconds")
var dot = [UInt8](repeating: 0, count: 1000); dot[0] = 255; dot[1] = 255
check(!WatchJudge.differ([UInt8](repeating: 0, count: 1000), dot), "a blinking cursor is too small to count")

// Updates
check(Updater.isNewer("0.10.0", than: "0.9.5") && !Updater.isNewer("0.9", than: "0.9.0") && !Updater.isNewer("0.8.9", than: "0.9.0"), "compares versions number by number")
func release(_ tag: String) -> Data {
    try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "assets": [["name": "MacRemote.dmg", "size": 10, "browser_download_url": "https://github.com/a.dmg"]]])
}
check((try? Updater.parse(release("v0.9.1")))?.version == "0.9.1", "reads a release")
check((try? Updater.parse(release("v0.9.1/../x"))) == nil && (try? Updater.parse(Data("{}".utf8))) == nil, "refuses an odd release")
check(Updater().trusts(URL(string: "https://github.com/a")!) && !Updater().trusts(URL(string: "https://github.com.example.com/a")!), "downloads only from GitHub")

// Route and delay in the activity log
func local(_ mac: (String, String), _ phone: (String, String)) -> Bool { LinkReport.isLocal(mac: (mac.0, mac.1), phone: (phone.0, phone.1)) }
check(local(("host", "192.168.1.20"), ("prflx", "192.168.1.31")), "a phone seen only by its packets is still on the local network")
check(!local(("host", "192.168.1.20"), ("prflx", "203.0.113.9")) && !local(("srflx", "203.0.113.5"), ("host", "192.168.1.31")), "a public address is the internet")
check(local(("host", "2401:db8:1:2::5"), ("prflx", "2401:db8:1:2::9")) && !local(("host", "2401:db8:1:2::5"), ("prflx", "2401:db8:9:2::9")), "compares IPv6 networks")
check(LinkReport.isPrivate("172.31.0.1") && !LinkReport.isPrivate("172.32.0.1") && LinkReport.isPrivate("fe80::1%en0") && !LinkReport.isPrivate("x"), "knows private addresses")
var delays = LinkReport.Delays()
check(delays.line == nil, "no delays before the phone says anything")
for value in [10, 20, 90] { delays.add(["fps": 60, "rttMs": value, "width": 2272, "height": 1474]) }
check(delays.line == "network round trip 20 ms (at worst 90); 60 frames a second, last at 2272 × 1474", "sums up the delays")

// Whether macOS acts on the app's events
/// A pretend pointer. `obeys` is whether posted moves arrive; a hand moves it 7 points at each of the first `hand` looks.
func pointerCheck(obeys: Bool, hand: Int = 0) -> (works: Bool, end: CGPoint) {
    var at = CGPoint(x: 400, y: 300), looks = 0
    let works = PointerCheck(location: {
        looks += 1
        if looks <= hand { at.x += 7 }
        return at
    }, move: { if obeys { at = $0 } }, pause: { _ in }).works()
    return (works, at)
}
check(pointerCheck(obeys: true) == (true, CGPoint(x: 400, y: 300)), "control works, and the pointer goes back")
check(!pointerCheck(obeys: false).works, "notices that macOS ignores the events")
check(pointerCheck(obeys: true, hand: 9).works, "a hand on the mouse isn't taken for a missing permission")
check(!pointerCheck(obeys: false, hand: 9).works, "a hand on the mouse doesn't hide a missing permission")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
