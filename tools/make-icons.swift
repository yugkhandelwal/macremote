// Draws MacRemote's icons from one design: a white laptop-and-phone glyph on a deep blue tile.
// Writes the Mac app icon (AppIcon.icns, via iconutil) and the phone page's Home Screen icons.
// Run: swift tools/make-icons.swift   (from the repository root)
import AppKit

let top = NSColor(red: 0.20, green: 0.50, blue: 1.00, alpha: 1)
let bottom = NSColor(red: 0.03, green: 0.17, blue: 0.47, alpha: 1)

/// `macTile` draws the macOS rounded tile with margin and shadow; otherwise the art fills the square
/// (iPhone rounds the corners itself). `glyphScale` is the glyph's width as a share of the tile.
func render(size: Int, macTile: Bool, glyphScale: CGFloat, to path: String) {
    let side = CGFloat(size)
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
        let tile: NSRect
        let path: NSBezierPath
        if macTile {
            // Apple's macOS grid: an 824-point tile centred on a 1024 canvas, corner radius about 185.
            let inset = side * 100 / 1024
            tile = rect.insetBy(dx: inset, dy: inset)
            path = NSBezierPath(roundedRect: tile, xRadius: side * 185 / 1024, yRadius: side * 185 / 1024)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowOffset = NSSize(width: 0, height: -side * 10 / 1024)
            shadow.shadowBlurRadius = side * 22 / 1024
            shadow.set()
            bottom.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            tile = rect
            path = NSBezierPath(rect: rect)
        }
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        NSGradient(starting: top, ending: bottom)!.draw(in: tile, angle: -90)
        // A soft sheen across the upper half, so the tile reads as a surface rather than flat paint.
        NSGradient(starting: NSColor.white.withAlphaComponent(0.16), ending: NSColor.white.withAlphaComponent(0))!
            .draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
        NSGraphicsContext.restoreGraphicsState()

        guard let symbol = NSImage(systemSymbolName: "laptopcomputer.and.iphone", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: tile.width * glyphScale * 0.62, weight: .medium)) else { return true }
        // Draw the outline symbol as a white template, keeping the screens hollow.
        let glyph = symbol.size
        let white = NSImage(size: glyph, flipped: false) { area in
            symbol.draw(in: area)
            NSColor.white.set()
            area.fill(using: .sourceAtop)
            return true
        }
        let target = NSRect(x: tile.midX - glyph.width / 2, y: tile.midY - glyph.height / 2, width: glyph.width, height: glyph.height)
        NSGraphicsContext.saveGraphicsState()
        let glow = NSShadow()
        glow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        glow.shadowOffset = NSSize(width: 0, height: -side * 6 / 1024)
        glow.shadowBlurRadius = side * 14 / 1024
        glow.set()
        white.draw(in: target)
        NSGraphicsContext.restoreGraphicsState()
        return true
    }
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: side, height: side)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let root = FileManager.default.currentDirectoryPath
let iconset = NSTemporaryDirectory() + "AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try! FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        // Small sizes get a larger glyph so it stays legible in lists and the menu bar's neighbours.
        let glyph: CGFloat = pixels <= 32 ? 0.84 : pixels <= 64 ? 0.78 : 0.74
        render(size: pixels, macTile: true, glyphScale: glyph,
               to: "\(iconset)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")
    }
}
let output = "\(root)/apps/mac-agent/MacRemote/MacRemote/AppIcon.icns"
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset, "-o", output]
try! iconutil.run()
iconutil.waitUntilExit()
precondition(iconutil.terminationStatus == 0, "iconutil failed")

let phone = "\(root)/apps/phone-web/public/icons"
render(size: 180, macTile: false, glyphScale: 0.74, to: "\(phone)/apple-touch-icon.png")
render(size: 192, macTile: false, glyphScale: 0.74, to: "\(phone)/icon-192.png")
render(size: 512, macTile: false, glyphScale: 0.74, to: "\(phone)/icon-512.png")
// Maskable icons may be cropped to a circle: keep the glyph within the middle 80%.
render(size: 512, macTile: false, glyphScale: 0.52, to: "\(phone)/icon-maskable-512.png")
print("Wrote \(output) and the phone icons")
