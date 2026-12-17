import AppKit
import ApplicationServices

/// One element of an app's window: the real thing through Accessibility, or a pretend one in tests.
protocol UINode: AnyObject {
    var role: String { get }
    var subrole: String { get }
    var label: String { get }
    var value: String { get }
    /// On, ticked or selected; nil when that means nothing for this element.
    var isOn: Bool? { get }
    var isEnabled: Bool { get }
    var canEdit: Bool { get }
    var children: [UINode] { get }
    /// Where it is on screen, if it says.
    var frame: CGRect? { get }
    func press() -> Bool
    func setText(_ text: String) -> Bool
}

/// Phone View: the front window's controls as a plain list the phone can draw at its own size.
enum PhoneView {
    struct Item {
        enum Kind: String { case section, heading, text, button, menu, toggle, choice, field, secret, link, row }
        let kind: Kind
        var name: String
        var value = ""
        var on: Bool?
        var enabled = true
        /// For a section: what part of the window it is, so the phone can fold away what's beside the content.
        var part = ""
        /// What a tap acts on. Nothing for text.
        var node: UINode?

        func json(_ index: Int) -> [String: Any] {
            var json: [String: Any] = ["i": index, "k": kind.rawValue, "n": name]
            if !value.isEmpty { json["v"] = value }
            if let on { json["on"] = on }
            if !enabled { json["off"] = true }
            if !part.isEmpty { json["r"] = part }
            return json
        }
    }

    static let maxItems = 400
    static let maxText = 2000
    private static let maxDepth = 40
    private static let seconds = 2.0

    /// Windows' own furniture, which is no use on a phone.
    private static let skipped: Set<String> = ["AXScrollBar", "AXSplitter", "AXGrowArea", "AXMenuBar", "AXRuler", "AXValueIndicator", "AXColumn"]
    private static let skippedSubroles: Set<String> = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXSortButton"]
    private static let sections: [String: (title: String, part: String)] = [
        "AXToolbar": ("Toolbar", "toolbar"), "AXOutline": ("List", "list"), "AXTable": ("List", "list"), "AXList": ("List", "list"),
        "AXMenu": ("Menu", "menu"), "AXWebArea": ("Page", "page")
    ]

    /// Turns a window into items. An open sheet or menu comes alone, since nothing else answers until it's closed.
    static func items(in window: UINode) -> [Item] {
        var reader = Reader(deadline: Date().addingTimeInterval(seconds), window: window.frame)
        reader.walk(reader.modal(in: window, depth: 0) ?? window, depth: 0)
        return tidy(reader.items)
    }

    private struct Reader {
        let deadline: Date
        let window: CGRect?
        /// Inside a web page, where lists and toolbars are part of the text rather than parts of the window.
        var inPage = false
        var items: [Item] = []
        var section = Item(kind: .section, name: "", part: "rest")
        var full: Bool { items.count >= maxItems || Date() > deadline }

        func modal(in node: UINode, depth: Int) -> UINode? {
            guard depth < 6, Date() < deadline else { return nil }
            for child in node.children {
                if child.role == "AXSheet" || child.role == "AXMenu" { return child }
                if ["AXRow", "AXWebArea", "AXStaticText"].contains(child.role) { continue }
                if let found = modal(in: child, depth: depth + 1) { return found }
            }
            return nil
        }

        mutating func walk(_ node: UINode, depth: Int) {
            guard depth < maxDepth, !full else { return }
            let role = node.role
            guard !skipped.contains(role), !skippedSubroles.contains(node.subrole) else { return }
            let label = readable(node.label)
            switch role {
            case "AXButton", "AXDisclosureTriangle":
                let name = label.isEmpty ? words(in: node) : label
                if !name.isEmpty { add(.button, name, node) }
            case "AXMenuItem":
                if !label.isEmpty { add(.button, label, node) }
            case "AXPopUpButton", "AXMenuButton", "AXComboBox":
                let value = clean(node.value)
                if !(label + value).isEmpty { add(.menu, label.isEmpty ? value : label, node, value: label.isEmpty ? "" : value) }
            case "AXCheckBox", "AXSwitch":
                let name = label.isEmpty ? words(in: node) : label
                if !name.isEmpty { add(.toggle, name, node, on: node.isOn ?? false) }
            case "AXRadioButton":
                let name = label.isEmpty ? words(in: node) : label
                if !name.isEmpty { add(.choice, name, node, on: node.isOn ?? false) }
            case "AXTextField", "AXTextArea", "AXSearchField":
                if node.subrole == "AXSecureTextField" { return add(.secret, label.isEmpty ? "Password" : label, node) }
                let text = node.value
                // Text too long to send whole can't be edited here: saving a shortened copy would lose the rest.
                if node.canEdit, text.count <= maxText { add(.field, label.isEmpty ? "Text" : label, node, value: text) }
                else if !text.isEmpty { items.append(Item(kind: .text, name: String(text.prefix(maxText)))) }
            case "AXLink":
                let name = label.isEmpty ? words(in: node) : label
                if !name.isEmpty { add(.link, name, node) }
            case "AXRow":
                let found = words(in: node)
                let name = found.isEmpty ? label : found
                if !name.isEmpty { add(.row, name, node, on: node.isOn ?? false) }
            case "AXHeading":
                let name = label.isEmpty ? words(in: node) : label
                if !name.isEmpty { items.append(Item(kind: .heading, name: name)) }
            case "AXStaticText":
                let text = clean(node.value.isEmpty ? node.label : node.value)
                if !text.isEmpty { items.append(Item(kind: .text, name: String(text.prefix(maxText)))) }
            case "AXImage":
                // Icons in Finder's icon view, and named pictures that can be pressed.
                if !label.isEmpty, node.canEdit || node.isOn != nil { add(.row, label, node, on: node.isOn ?? false) }
            default:
                guard let found = sections[role], !inPage else {
                    for child in node.children { walk(child, depth: depth + 1) }
                    return
                }
                let outer = section
                let beside = found.part == "list" && isBeside(node, label)
                section = Item(kind: .section, name: label.isEmpty ? (beside ? "Sidebar" : found.title) : label, part: beside ? "sidebar" : found.part)
                items.append(section)
                inPage = role == "AXWebArea"
                for child in node.children { walk(child, depth: depth + 1) }
                inPage = false
                // What follows belongs to the part around this one again.
                section = outer
                items.append(outer)
            }
        }

        /// A sidebar is a list against the window's left edge that leaves most of the width to something else.
        private func isBeside(_ node: UINode, _ label: String) -> Bool {
            if label.localizedCaseInsensitiveContains("sidebar") { return true }
            guard let window, let frame = node.frame, window.width > 0 else { return false }
            return frame.width < window.width * 0.45 && frame.minX - window.minX < window.width * 0.1
        }

        private mutating func add(_ kind: Item.Kind, _ name: String, _ node: UINode, value: String = "", on: Bool? = nil) {
            items.append(Item(kind: kind, name: String(name.prefix(200)), value: value, on: on, enabled: node.isEnabled, node: node))
        }

        /// The first few pieces of text inside an element, for a row or a button that has no name of its own.
        private func words(in node: UINode) -> String {
            var found: [String] = []
            func collect(_ node: UINode, _ depth: Int) {
                guard depth < 8, found.count < 3, Date() < deadline else { return }
                for child in node.children where found.count < 3 {
                    if child.subrole == "AXSecureTextField" { continue }
                    let isText = ["AXStaticText", "AXTextField", "AXHeading"].contains(child.role)
                    let text = clean(isText && !child.value.isEmpty ? child.value : child.label)
                    if !text.isEmpty, !found.contains(text) { found.append(text) } else { collect(child, depth + 1) }
                }
            }
            collect(node, 0)
            return found.joined(separator: " · ")
        }
    }

    /// A label worth showing: not the name of a symbol such as "chevron.right", which some apps leave in place of one.
    private static func readable(_ label: String) -> String {
        let label = clean(label)
        return label.wholeMatch(of: /[a-z0-9]+(\.[a-z0-9]+)+/) == nil ? label : ""
    }

    private static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Joins runs of text, which web pages split at every link and bold word, and drops sections with nothing in them.
    private static func tidy(_ items: [Item]) -> [Item] {
        var result: [Item] = []
        for item in items {
            if item.kind == .text, let last = result.last, last.kind == .text, last.name.count + item.name.count < 600 {
                if last.name != item.name { result[result.count - 1].name += " " + item.name }
            } else if let last = result.last, last.kind == item.kind, last.name == item.name, last.value == item.value,
                      [.button, .link].contains(item.kind) {
                // A picture and its caption often lead to the same place.
                continue
            } else {
                if item.kind == .section, result.last?.kind == .section { result.removeLast() }
                result.append(item)
            }
        }
        if result.last?.kind == .section { result.removeLast() }
        return result
    }
}

/// Reads and works the front window for one phone.
final class PhoneViewReader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "MacRemote.phoneview", qos: .userInitiated)
    private let front: @Sendable () -> (app: String, title: String, window: UINode)?
    private var items: [PhoneView.Item] = []
    private var generation = 0
    private var last = Data()

    init(testMode: Bool) {
        if testMode {
            let pretend = PretendNode.window()
            front = { ("Finder", "Projects", pretend) }
        } else {
            front = { AXNode.frontWindow() }
        }
    }

    /// `known` is the generation the phone already has: an unchanged window answers with `same`, not the whole list.
    func read(known: Int?, reply: @escaping ([String: Any]) -> Void) {
        queue.async { [self] in
            guard let front = front() else {
                return reply(["error": "The app in front on your Mac has no window to show here. Switch to another app, or use the picture."])
            }
            let items = PhoneView.items(in: front.window)
            let list = items.enumerated().map { $1.json($0) }
            let body: [String: Any] = ["app": front.app, "title": front.title, "items": list]
            let data = (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
            guard data.count < 200_000 else { return reply(["error": "This window has too much in it to show here. Use the picture instead."]) }
            if data != last {
                last = data
                generation += 1
            }
            // Keep the newest elements even when they look the same: apps rebuild theirs.
            self.items = items
            if known == generation { return reply(["same": true, "g": generation]) }
            reply(body.merging(["g": generation]) { $1 })
        }
    }

    /// Presses or fills in one item, if the window still is what the phone was showing.
    func act(_ message: [String: Any], reply: @escaping ([String: Any]) -> Void) {
        let index = (message["i"] as? NSNumber)?.intValue ?? -1
        let known = (message["g"] as? NSNumber)?.intValue
        let text = message["v"] as? String
        queue.async { [self] in
            guard known == generation, items.indices.contains(index), let node = items[index].node else {
                return reply(["error": "That window has changed. Try again."])
            }
            let item = items[index]
            let isField = item.kind == .field || item.kind == .secret
            guard isField == (text != nil), (text?.count ?? 0) <= PhoneView.maxText else { return reply(["error": "That can't be changed from here."]) }
            let done = text.map(node.setText) ?? node.press()
            reply(done ? [:] : ["error": "\(item.name) didn't respond. Use the picture for this one."])
        }
    }
}

/// An element of a real app, read through Accessibility.
final class AXNode: UINode {
    private let element: AXUIElement
    private let attributes: [String: Any]
    private static let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
                                kAXEnabledAttribute, kAXSelectedAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute]

    init(_ element: AXUIElement) {
        self.element = element
        // All in one request: a round trip to the app for each one would take seconds on a full window.
        var values: CFArray?
        AXUIElementCopyMultipleAttributeValues(element, Self.names as CFArray, [], &values)
        var found: [String: Any] = [:]
        for (name, value) in zip(Self.names, values as? [Any] ?? []) where CFGetTypeID(value as CFTypeRef) != AXValueGetTypeID() { found[name] = value }
        attributes = found
    }

    static func frontWindow() -> (app: String, title: String, window: UINode)? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // An app that hangs must not hang the phone.
        AXUIElementSetMessagingTimeout(element, 0.5)
        guard let window = copy(element, kAXFocusedWindowAttribute) ?? copy(element, kAXMainWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        let node = AXNode(window as! AXUIElement)
        return (app.localizedName ?? "App", node.text(kAXTitleAttribute), node)
    }

    private static func copy(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func text(_ name: String) -> String { attributes[name] as? String ?? "" }
    var role: String { text(kAXRoleAttribute) }
    var subrole: String { text(kAXSubroleAttribute) }
    var label: String {
        if let name = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute].map(text).first(where: { !$0.isEmpty }) { return name }
        // A tooltip can stand in for a name, but not when it's a whole sentence.
        let help = text(kAXHelpAttribute)
        return help.count <= 32 ? help : ""
    }
    var value: String {
        guard subrole != kAXSecureTextFieldSubrole else { return "" }
        return text(kAXValueAttribute)
    }
    var isOn: Bool? {
        if role == "AXRow" || role == "AXImage" { return attributes[kAXSelectedAttribute] as? Bool }
        return (attributes[kAXValueAttribute] as? NSNumber)?.boolValue
    }
    var isEnabled: Bool { attributes[kAXEnabledAttribute] as? Bool ?? true }
    var canEdit: Bool { settable(kAXValueAttribute) }

    var children: [UINode] {
        // A long list gives its rows directly; its other children repeat them as columns.
        for name in [kAXRowsAttribute, kAXChildrenAttribute] {
            if name == kAXRowsAttribute, !["AXOutline", "AXTable"].contains(role) { continue }
            var found: CFArray?
            guard AXUIElementCopyAttributeValues(element, name as CFString, 0, CFIndex(PhoneView.maxItems), &found) == .success,
                  let elements = found as? [AXUIElement], !elements.isEmpty else { continue }
            return elements.map(AXNode.init)
        }
        return []
    }

    var frame: CGRect? {
        guard let position = Self.copy(element, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = Self.copy(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
        return rect
    }

    private func settable(_ name: String) -> Bool {
        var answer = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &answer) == .success && answer.boolValue
    }

    private var actions: [String] {
        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        return names as? [String] ?? []
    }

    /// Opens, presses or selects: the first of those the element knows. A row selected already is opened.
    func press() -> Bool {
        let available = actions
        if role == "AXRow" || role == "AXImage" {
            if isOn != true, settable(kAXSelectedAttribute),
               AXUIElementSetAttributeValue(element, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success { return true }
            if let opener = opener(depth: 0) { return AXUIElementPerformAction(opener, "AXOpen" as CFString) == .success }
        }
        for action in [kAXPressAction, kAXPickAction, kAXShowMenuAction, kAXConfirmAction] where available.contains(action) {
            // Opening a menu can report a timeout, because the app is busy showing it.
            let result = AXUIElementPerformAction(element, action as CFString)
            return result == .success || result == .cannotComplete
        }
        return false
    }

    private func opener(depth: Int) -> AXUIElement? {
        if actions.contains("AXOpen") { return element }
        guard depth < 4 else { return nil }
        return children.lazy.compactMap { ($0 as? AXNode)?.opener(depth: depth + 1) }.first
    }

    func setText(_ text: String) -> Bool {
        AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        return AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, text as CFString) == .success
    }
}

/// A pretend window for test mode and the unit tests, shaped like the ones Finder and Safari describe.
final class PretendNode: UINode {
    let role: String
    let subrole: String
    let label: String
    var value: String
    var isOn: Bool?
    let isEnabled: Bool
    let canEdit: Bool
    var children: [UINode]
    var frame: CGRect?
    var onPress: (PretendNode) -> Void = { _ in }

    init(_ role: String, _ label: String = "", value: String = "", subrole: String = "", on: Bool? = nil, enabled: Bool = true,
         edit: Bool = false, _ children: [PretendNode] = []) {
        self.role = role
        self.label = label
        self.value = value
        self.subrole = subrole
        isOn = on
        isEnabled = enabled
        canEdit = edit
        self.children = children
    }

    convenience init(_ role: String, _ children: [PretendNode]) { self.init(role, "", children) }

    func press() -> Bool {
        if isOn != nil { isOn?.toggle() }
        print("phone view press \(label.isEmpty ? role : label)")
        onPress(self)
        return true
    }

    func setText(_ text: String) -> Bool {
        value = text
        print("phone view set \(label) to \(text.count) characters")
        return true
    }

    static func row(_ words: String..., on: Bool = false) -> PretendNode {
        PretendNode("AXRow", on: on, [PretendNode("AXCell", words.map { PretendNode("AXTextField", value: $0) })])
    }

    static func window() -> PretendNode {
        let sort = PretendNode("AXMenuButton", "Group")
        sort.onPress = { button in
            button.children = [PretendNode("AXMenu", ["Name", "Kind", "Date Modified"].map { title in
                let item = PretendNode("AXMenuItem", title)
                item.onPress = { _ in button.children = [] }
                return item
            })]
        }
        return PretendNode("AXWindow", "Projects", [
            PretendNode("AXButton", subrole: "AXCloseButton"),
            PretendNode("AXToolbar", [
                PretendNode("AXButton", "Back"), PretendNode("AXButton", "Forward", enabled: false), sort,
                PretendNode("AXTextField", "Search", subrole: "AXSearchField", edit: true)
            ]),
            PretendNode("AXSplitGroup", [
                PretendNode("AXScrollArea", [PretendNode("AXOutline", "Sidebar", [row("AirDrop"), row("Projects", on: true), row("Downloads")])]),
                PretendNode("AXSplitter"),
                PretendNode("AXScrollArea", [PretendNode("AXTable", "Files", [
                    row("Launch plan.txt", "Today at 09:12", "4 KB"), row("Budget.numbers", "Yesterday", "212 KB"), row("Photos", "12 December", "Folder")
                ]), PretendNode("AXScrollBar")])
            ]),
            PretendNode("AXGroup", [PretendNode("AXStaticText", value: "3 items,"), PretendNode("AXStaticText", value: "182 GB available")]),
            PretendNode("AXCheckBox", "Show hidden files", on: false)
        ])
    }
}
