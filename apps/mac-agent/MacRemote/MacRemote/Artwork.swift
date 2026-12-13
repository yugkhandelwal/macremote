import SwiftUI

// Original hardware portraits, drawn in code so they stay sharp at any size and follow light and dark.
// Lit from the upper left: gradient shells, a specular edge, a screen reflection, a soft floor shadow.

/// A trapezoid: the top edge is inset by `inset` of the width on each side, for surfaces seen in perspective.
struct Trapezoid: Shape {
    var inset: CGFloat
    var corner: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let dx = rect.width * inset
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + dx + corner, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - dx - corner, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - dx + corner * 0.3, y: rect.minY + corner * 0.6),
                          control: CGPoint(x: rect.maxX - dx, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - corner, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + corner, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - corner), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + dx - corner * 0.3, y: rect.minY + corner * 0.6))
        path.addQuadCurve(to: CGPoint(x: rect.minX + dx + corner, y: rect.minY), control: CGPoint(x: rect.minX + dx, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// The screen fill, shared by both devices so they read as one family: one cobalt, lighter where the light falls.
private func screenFill(lit: Bool) -> LinearGradient {
    LinearGradient(colors: lit ? [Color(hex: 0x4F78F0), Palette.actionFill, Color(hex: 0x0B1440)]
                               : [Color(hex: 0x3A4050), Color(hex: 0x1C2029)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// A diagonal sheen across glass, brightest at the upper left.
private var reflection: some View {
    LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0),
                           .init(color: .white.opacity(0.06), location: 0.42),
                           .init(color: .clear, location: 0.43)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
        .blendMode(.screen)
}

/// A soft contact shadow on the floor under a device.
private struct FloorShadow: View {
    var body: some View {
        Ellipse()
            .fill(.black.opacity(0.35))
            .blur(radius: 10)
            .scaleEffect(x: 1, y: 0.35)
    }
}

/// A laptop in a gentle three-quarter view: lid with bezel and glowing screen, hinge, keyboard deck in perspective.
struct MacArt: View {
    var lit = true

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let lidW = w * 0.8, lidH = w * 0.54
            let deckH = w * 0.13
            ZStack(alignment: .top) {
                FloorShadow()
                    .frame(width: w * 1.02, height: w * 0.16)
                    .offset(y: lidH + deckH - w * 0.05)
                // Lid
                RoundedRectangle(cornerRadius: w * 0.035, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.shellHi, Palette.shellLo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: w * 0.028, style: .continuous)
                            .fill(Palette.bezel)
                            .overlay(
                                RoundedRectangle(cornerRadius: w * 0.012, style: .continuous)
                                    .fill(screenFill(lit: lit))
                                    .overlay(alignment: .topLeading) { screenContent(w: w, lidH: lidH) }
                                    .overlay(reflection.clipShape(RoundedRectangle(cornerRadius: w * 0.012)))
                                    .padding(w * 0.022)
                            )
                            .overlay(alignment: .top) {
                                Capsule().fill(Palette.bezel).frame(width: w * 0.08, height: w * 0.018).offset(y: w * 0.012)
                            }
                            .padding(w * 0.008)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: w * 0.035, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .clear, .black.opacity(0.2)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    )
                    .frame(width: lidW, height: lidH)
                // Deck
                Trapezoid(inset: 0.06, corner: w * 0.012)
                    .fill(LinearGradient(colors: [Palette.shellHi, Palette.shellLo], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        // Keyboard well and trackpad, foreshortened.
                        VStack(spacing: deckH * 0.12) {
                            Trapezoid(inset: 0.03)
                                .fill(Palette.bezel.opacity(0.55))
                                .overlay(KeyGrid().stroke(Palette.shellLo.opacity(0.6), lineWidth: 0.5).clipShape(Trapezoid(inset: 0.03)))
                                .frame(width: w * 0.66, height: deckH * 0.38)
                            Trapezoid(inset: 0.02, corner: 2)
                                .fill(Palette.shellLo.opacity(0.45))
                                .frame(width: w * 0.24, height: deckH * 0.26)
                        }
                        .padding(.top, deckH * 0.1)
                    )
                    .overlay(alignment: .top) {
                        Rectangle().fill(.white.opacity(0.4)).frame(width: lidW * 0.98, height: 1)
                    }
                    .frame(width: w, height: deckH)
                    .offset(y: lidH)
                // Front lip
                UnevenRoundedRectangle(bottomLeadingRadius: w * 0.03, bottomTrailingRadius: w * 0.03, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.shellLo, Palette.shellLo.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        UnevenRoundedRectangle(bottomLeadingRadius: w * 0.012, bottomTrailingRadius: w * 0.012)
                            .fill(Palette.bezel.opacity(0.25))
                            .frame(width: w * 0.14, height: w * 0.008)
                    }
                    .frame(width: w, height: w * 0.018)
                    .offset(y: lidH + deckH)
            }
            .frame(width: w, height: geo.size.height, alignment: .top)
            .saturation(lit ? 1 : 0.25)
        }
        .aspectRatio(1 / 0.72, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// One restrained accent on the screen: a window and a dock line.
    private func screenContent(w: CGFloat, lidH: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: w * 0.01, style: .continuous)
                .fill(.white.opacity(lit ? 0.2 : 0.07))
                .overlay(alignment: .top) {
                    Rectangle().fill(.white.opacity(lit ? 0.18 : 0.05)).frame(height: w * 0.02)
                }
                .frame(width: w * 0.32, height: lidH * 0.42)
                .offset(x: w * 0.08, y: lidH * 0.14)
            Capsule()
                .fill(.white.opacity(lit ? 0.22 : 0.07))
                .frame(width: w * 0.26, height: w * 0.018)
                .offset(x: w * 0.24, y: lidH * 0.78)
        }
    }
}

/// Faint key rows for the keyboard well.
private struct KeyGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for row in 1..<4 {
            let y = rect.minY + rect.height * CGFloat(row) / 4
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        for col in 1..<14 {
            let x = rect.minX + rect.width * CGFloat(col) / 14
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        return path
    }
}

/// An iPhone: titanium rail, black bezel, dynamic island, glowing screen with a trackpad tile and key row,
/// hinting at its role as the controller.
struct PhoneArt: View {
    var lit = true

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                FloorShadow()
                    .frame(width: w * 1.1, height: w * 0.4)
                    .offset(y: geo.size.height * 0.5)
                RoundedRectangle(cornerRadius: w * 0.2, style: .continuous)
                    .fill(LinearGradient(colors: [Palette.shellHi, Palette.shellLo], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        RoundedRectangle(cornerRadius: w * 0.18, style: .continuous)
                            .fill(Palette.bezel)
                            .overlay(
                                RoundedRectangle(cornerRadius: w * 0.145, style: .continuous)
                                    .fill(screenFill(lit: lit))
                                    .overlay { screenContent(w: w) }
                                    .overlay(reflection.clipShape(RoundedRectangle(cornerRadius: w * 0.145, style: .continuous)))
                                    .padding(w * 0.035)
                            )
                            .overlay(alignment: .top) {
                                Capsule().fill(.black).frame(width: w * 0.28, height: w * 0.075).padding(.top, w * 0.075)
                            }
                            .padding(w * 0.028)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: w * 0.2, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .clear, .black.opacity(0.25)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    )
                    // Side button on the rail.
                    .overlay(alignment: .trailing) {
                        Capsule().fill(Palette.shellLo).frame(width: max(1.5, w * 0.025), height: w * 0.22)
                            .offset(x: w * 0.012, y: -w * 0.35)
                    }
            }
            .saturation(lit ? 1 : 0.25)
        }
        .aspectRatio(0.49, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func screenContent(w: CGFloat) -> some View {
        VStack(spacing: w * 0.05) {
            Spacer()
            RoundedRectangle(cornerRadius: w * 0.06, style: .continuous)
                .fill(.white.opacity(lit ? 0.16 : 0.06))
                .overlay(RoundedRectangle(cornerRadius: w * 0.06, style: .continuous).strokeBorder(.white.opacity(lit ? 0.18 : 0.05)))
                .frame(width: w * 0.66, height: w * 0.6)
            HStack(spacing: w * 0.04) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: w * 0.02).fill(.white.opacity(lit ? 0.2 : 0.07)).frame(width: w * 0.12, height: w * 0.08)
                }
            }
            .padding(.bottom, w * 0.14)
        }
    }
}

/// Mac and iPhone facing each other, joined by one curved link: the product's one motif and its one glow.
/// Off: muted and dashed. Ready: the link fades up once, then holds.
/// Connected: three light pulses travel from the phone to the Mac when the session starts, then the link holds.
/// The scene tilts gently toward the pointer. Motion stops under Reduce Motion or when the window is inactive.
struct PairingHero: View {
    var reachability: Reachability
    var interactive = true
    @State private var tilt = CGSize.zero
    /// When the current lit state began; its motion runs for `motionSeconds`, then settles.
    @State private var motionStart = Date()
    @State private var settled = false
    /// Ready only: dimmed at rest of each breath; animated by SwiftUI, so no per-frame redraw of the scene.
    @State private var dimmed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    private let motionSeconds = 8.0
    /// Per-frame updates are needed only for the pulses travelling along the link when a session starts.
    private var animates: Bool { !reduceMotion && activeState != .inactive && reachability == .connected && !settled }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                MacArt(lit: reachability.isLit)
                    .rasterized()
                    .frame(width: w * 0.68)
                    .position(x: w * 0.38, y: h * 0.53)
                    .offset(x: tilt.width * 2, y: tilt.height * 1.5)
                PhoneArt(lit: reachability.isLit)
                    .rasterized()
                    .frame(width: w * 0.16)
                    .rotationEffect(.degrees(-9))
                    .position(x: w * 0.86, y: h * 0.6)
                    .offset(x: tilt.width * 5, y: tilt.height * 3.5)
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !animates)) { context in
                    link(w: w, h: h, elapsed: animates ? context.date.timeIntervalSince(motionStart) : nil)
                }
                .compositingGroup()
                .opacity(dimmed ? 0.55 : 1)
                .offset(x: tilt.width * 3.5, y: tilt.height * 2.5)
            }
            .rotation3DEffect(.degrees(Double(tilt.width) * 3), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotation3DEffect(.degrees(Double(-tilt.height) * 2), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard interactive, !reduceMotion else { return }
                withAnimation(.smooth(duration: 0.5)) {
                    switch phase {
                    case let .active(point):
                        tilt = CGSize(width: (point.x / w - 0.5) * 2, height: (point.y / h - 0.5) * 2)
                    case .ended:
                        tilt = .zero
                    }
                }
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
        .animation(Motion.gentle, value: reachability)
        .task(id: reachability) {
            motionStart = .now
            settled = false
            dimmed = false
            if reachability == .ready, !reduceMotion {
                // One fade up as the link comes alive, then it holds still.
                dimmed = true
                withAnimation(.easeOut(duration: 0.8)) { dimmed = false }
            }
            try? await Task.sleep(for: .seconds(motionSeconds))
            settled = true
        }
        .accessibilityHidden(true)
    }

    private func linkPath(w: CGFloat, h: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: w * 0.84, y: h * 0.32))
            path.addQuadCurve(to: CGPoint(x: w * 0.63, y: h * 0.2), control: CGPoint(x: w * 0.78, y: h * 0.0))
        }
    }

    /// `elapsed` is nil once the motion has settled (or never runs): the link is drawn still.
    @ViewBuilder private func link(w: CGFloat, h: CGFloat, elapsed: TimeInterval?) -> some View {
        let path = linkPath(w: w, h: h)
        let lit = reachability.isLit
        let breathe = 1.0
        ZStack {
            path.stroke(lit ? Palette.action.opacity(breathe) : Palette.inkSecondary.opacity(0.45),
                        style: StrokeStyle(lineWidth: lit ? 2.5 : 2, lineCap: .round, dash: lit ? [] : [3, 6]))
                .shadow(color: lit ? Palette.action.opacity(0.7 * breathe) : .clear, radius: 6)
            if reachability == .connected, let elapsed {
                ForEach(0..<3, id: \.self) { index in
                    let t = (elapsed / 1.8 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                    let point = path.trimmedPath(from: 0, to: max(0.001, t)).currentPoint ?? .zero
                    Circle()
                        .fill(.white)
                        .frame(width: 6, height: 6)
                        .opacity(sin(t * .pi))
                        .position(point)
                }
            }
            ForEach([CGPoint(x: w * 0.84, y: h * 0.32), CGPoint(x: w * 0.63, y: h * 0.2)], id: \.x) { point in
                Circle()
                    .fill(lit ? Palette.action : Palette.inkSecondary.opacity(0.5))
                    .frame(width: 7, height: 7)
                    .position(point)
            }
        }
    }
}
