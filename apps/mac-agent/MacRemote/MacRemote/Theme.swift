import AppKit
import SwiftUI

// MARK: Tokens

/// Color tokens from apps/mac-agent/DESIGN.md, resolved for light and dark appearance.
enum Palette {
    static let canvas = dynamic(light: 0xF5F6F9, dark: 0x101218)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x191D27)
    static let inset = dynamic(light: 0xEDF0F6, dark: 0x232938)
    static let ink = dynamic(light: 0x151924, dark: 0xF2F4F8)
    static let inkSecondary = dynamic(light: 0x4F5B70, dark: 0xABB6CA)
    static let divider = dynamic(light: 0xDBE0EA, dark: 0x333B4E)
    static let action = dynamic(light: 0x254FD2, dark: 0x92AAFF)
    static let artAccent = dynamic(light: 0x7264D9, dark: 0xAEA1FF)
    /// Success and warning tuned to pass 4.5:1 as text on `surface` in both appearances.
    static let ready = dynamic(light: 0x1E8A4C, dark: 0x5BD48B)
    static let warning = dynamic(light: 0xB25E00, dark: 0xFFB454)
    static let danger = dynamic(light: 0xC62E2E, dark: 0xFF7A7A)
    /// Fills behind white text: deep enough for 4.5:1 in both appearances (the light `action` and `danger` are for text).
    static let actionFill = dynamic(light: 0x254FD2, dark: 0x3D63E0)
    static let dangerFill = dynamic(light: 0xB42828, dark: 0xC93434)
    /// Shell colors for the hardware art.
    static let shellHi = dynamic(light: 0xE9ECF2, dark: 0x4A5163)
    static let shellLo = dynamic(light: 0xB7BDCA, dark: 0x262B37)
    static let bezel = dynamic(light: 0x1B1F2A, dark: 0x0B0D12)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

enum Metrics {
    static let pageMargin: CGFloat = 32
    static let cardRadius: CGFloat = 16
    static let insetRadius: CGFloat = 12
}

/// Motion tokens. Every caller pairs them with a Reduce Motion fallback through `Motion.pick`.
enum Motion {
    /// Hover, press, small state flips.
    static let quick = Animation.snappy(duration: 0.18)
    /// Cards, pages, panels.
    static let standard = Animation.smooth(duration: 0.32)
    /// Art and atmosphere.
    static let gentle = Animation.easeInOut(duration: 0.6)
    /// Under Reduce Motion, everything becomes a short fade.
    static func pick(_ animation: Animation, reduce: Bool) -> Animation { reduce ? .easeInOut(duration: 0.15) : animation }
}

// MARK: Ambient tint

private struct AmbientTintKey: EnvironmentKey {
    static let defaultValue: Color = Palette.action
}

extension EnvironmentValues {
    /// The color the window's atmosphere takes on: the current reachability's tint.
    var ambientTint: Color {
        get { self[AmbientTintKey.self] }
        set { self[AmbientTintKey.self] = newValue }
    }
}

/// The detail pane's background: the matte canvas with one faint wash of the state's color at the top,
/// so the window reads differently when off, ready or connected.
struct AmbientCanvas: View {
    @Environment(\.ambientTint) private var tint
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Palette.canvas
            LinearGradient(colors: [tint.opacity(scheme == .dark ? 0.10 : 0.06), .clear], startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
        .animation(Motion.gentle, value: tint)
        .accessibilityHidden(true)
    }
}

// MARK: Surfaces

/// A solid rounded card on the `surface` color with a hairline border.
/// Only the live session card is `lifted`: one soft shadow marks the one thing happening now.
struct CardBackground: ViewModifier {
    var padding: CGFloat = 20
    var lifted = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.divider))
            .shadow(color: .black.opacity(lifted ? 0.10 : 0), radius: 16, y: 6)
    }
}

extension View {
    func card(padding: CGFloat = 20, lifted: Bool = false) -> some View { modifier(CardBackground(padding: padding, lifted: lifted)) }

    /// Flattens a static drawing into one bitmap layer, so moving or tilting it doesn't redraw its gradients and blurs.
    /// `margin` keeps soft shadows that spill past the frame from being clipped.
    func rasterized(margin: CGFloat = 16) -> some View {
        padding(margin).drawingGroup().padding(-margin)
    }

    /// Liquid Glass on macOS 26 and later, a regular material before that. Only for layers floating over content.
    @ViewBuilder func floatingGlass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.white.opacity(0.12), lineWidth: 1))
        }
    }

    /// Groups adjacent glass so it blends as one layer on macOS 26; does nothing earlier.
    @ViewBuilder func glassGroup(spacing: CGFloat = 12) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}

/// A page in the main window's detail pane: big title, optional subtitle and trailing actions, then content.
/// Pages sit on the ambient canvas; switching pages is a short cross-fade in `HomeView`.
struct Page<Actions: View, Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(.system(size: 30, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 13)).foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    Spacer(minLength: 12)
                    actions()
                }
                content()
            }
            .padding(.horizontal, Metrics.pageMargin)
            .padding(.top, 36)
            .padding(.bottom, 80)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .background { AmbientCanvas() }
    }
}

extension Page where Actions == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, actions: { EmptyView() }, content: content)
    }
}

/// A titled group of settings-style rows on one card, with an optional footer below it.
struct SettingsGroup<Content: View>: View {
    let title: String
    var footer: String?
    /// A quiet button at the end of the title line.
    var action: (title: String, run: () -> Void)?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if let action {
                    Button(action.title, action: action.run)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.action)
                }
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) {
                SwiftUI.Group(subviews: content()) { rows in
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Rectangle().fill(Palette.divider).frame(height: 1).padding(.leading, 56) }
                        row
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .card(padding: 0)
            if let footer {
                Text(footer)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// A small round ••• button that opens a menu, the same everywhere a thing has more than one action.
struct MoreMenu<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content
    @State private var hovering = false

    var body: some View {
        Menu(content: content) {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(hovering ? Palette.ink : Palette.inkSecondary)
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .background(hovering ? Palette.divider : Palette.surface.opacity(0.8), in: Circle())
        .animation(Motion.quick, value: hovering)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Lifts a card by a point under the pointer. Layout never moves, and Reduce Motion keeps only the shadow.
private struct HoverLift: ViewModifier {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(hovering ? 0.12 : 0), radius: 12, y: 5)
            .offset(y: hovering && !reduceMotion ? -1 : 0)
            .animation(Motion.quick, value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Tints a list row under the pointer.
private struct RowHover: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(Palette.inset.opacity(hovering ? 0.6 : 0))
            .animation(Motion.quick, value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverLift() -> some View { modifier(HoverLift()) }
    func rowHover() -> some View { modifier(RowHover()) }
}

/// A leading icon tile: the symbol in its tint on a faint tint of the same color.
/// Rows use the action color; only rows with a real state (permissions, warnings) use a status color.
struct IconTile: View {
    let symbol: String
    var tint: Color = Palette.action
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One settings row: label, optional explanation, trailing control.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var detail: String?
    var symbol: String?
    var symbolTint: Color = Palette.action
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let symbol { IconTile(symbol: symbol, tint: symbolTint, size: 28) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 54)
    }
}

/// A row that's a switch: label on the left, native switch on the right, whole row is the toggle's label.
struct SwitchRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    var symbolTint: Color = Palette.action
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, detail: detail, symbol: symbol, symbolTint: symbolTint) {
            Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Status

/// The words and symbols for this Mac's reachability, shared by the sidebar, Overview and menu bar.
enum Reachability: Equatable {
    case cantStart, needsSetup, off, connecting, unreachable, ready, connected

    @MainActor init(_ model: AppModel) {
        if model.startupError != nil { self = .cantStart }
        else if !model.hasRelay { self = .needsSetup }
        else if model.session != nil { self = .connected }
        else {
            switch model.state {
            case .off: self = .off
            case .connecting: self = model.relayProblem == nil ? .connecting : .unreachable
            case .ready, .inSession: self = .ready
            }
        }
    }

    var word: String {
        switch self {
        case .cantStart: "Can't start"
        case .needsSetup: "Needs setup"
        case .off: "Off"
        case .connecting: "Connecting…"
        case .unreachable: "Not reachable"
        case .ready: "Ready"
        case .connected: "Connected"
        }
    }

    var symbol: String? {
        switch self {
        case .cantStart: "exclamationmark.octagon.fill"
        case .needsSetup: "exclamationmark.triangle.fill"
        case .off: "power"
        case .connecting: nil
        case .unreachable: "wifi.exclamationmark"
        case .ready: "checkmark.circle.fill"
        case .connected: "iphone.radiowaves.left.and.right"
        }
    }

    var tint: Color {
        switch self {
        case .cantStart: Palette.danger
        case .needsSetup, .unreachable: Palette.warning
        case .off, .connecting: Palette.inkSecondary
        case .ready: Palette.ready
        case .connected: Palette.action
        }
    }

    /// The window's atmosphere: quiet grey when off, the state color otherwise.
    var ambient: Color {
        switch self {
        case .off, .connecting: Palette.inkSecondary
        default: tint
        }
    }

    /// Whether the art should glow (the link is live) or stay muted.
    var isLit: Bool { self == .ready || self == .connected }
}

/// Symbol plus word, never color alone. Symbols animate: connected waves move, ready bounces once.
struct StatusBadge: View {
    let symbol: String?
    let text: String
    let tint: Color
    var large = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: large ? 6 : 5) {
            if let symbol {
                icon(symbol)
                    .font(.system(size: large ? 13 : 11, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
            } else {
                ProgressView().controlSize(.mini)
            }
            Text(text)
                .font(.system(size: large ? 13 : 12, weight: .semibold))
                .contentTransition(.interpolate)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, large ? 10 : 8)
        .padding(.vertical, large ? 5 : 3)
        .background(tint.opacity(0.13), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.22)))
        .animation(Motion.quick, value: text)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func icon(_ name: String) -> some View {
        let image = Image(systemName: name)
        if reduceMotion {
            image
        } else if name.contains("radiowaves") {
            image.symbolEffect(.variableColor.iterative.dimInactiveLayers, options: .repeat(3))
        } else if name == "checkmark.circle.fill" {
            image.symbolEffect(.bounce, options: .nonRepeating, value: text)
        } else {
            image
        }
    }
}

// MARK: HUD

/// A short message floating at the bottom of the window on Liquid Glass, for things that just happened.
struct HUDMessage: Equatable, Identifiable {
    let id = UUID()
    let text: String

    var symbol: String {
        let lower = text.lowercased()
        if ["can't", "couldn't", "failed", "refused", "expired", "cancelled", "not ", "isn't", "lost", "no display"].contains(where: lower.contains) {
            return "exclamationmark.circle.fill"
        }
        if lower.contains("removed") || lower.contains("stopped") || lower.contains("off") || lower.contains("disconnected") || lower.contains("ended") { return "minus.circle.fill" }
        return "checkmark.circle.fill"
    }

    var tint: Color {
        switch symbol {
        case "exclamationmark.circle.fill": Palette.warning
        case "minus.circle.fill": Palette.inkSecondary
        default: Palette.ready
        }
    }
}

struct HUDView: View {
    let message: HUDMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: message.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(message.tint)
                .symbolEffect(.bounce, value: message.id)
            Text(message.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: 460)
        .floatingGlass(in: Capsule())
        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
