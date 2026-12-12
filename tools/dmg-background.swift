// Draws the DMG window background: a title, an arrow from the app to Applications, and a first-open hint.
// Writes 1x and 2x PNGs; tools/make-dmg.sh joins them into one HiDPI TIFF.
// Run: swift tools/dmg-background.swift <output-folder>
import AppKit

let width: CGFloat = 640, height: CGFloat = 420
// Icon centres, measured from the top-left, must match the positions in make-dmg.sh.
let appCenter = CGPoint(x: 170, y: 200), applicationsCenter = CGPoint(x: 470, y: 200)

func draw(scale: CGFloat, to path: String) {
    let pixels = NSSize(width: width * scale, height: height * scale)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pixels.width), pixelsHigh: Int(pixels.height),
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let flip = { (y: CGFloat) in height - y }   // AppKit draws from the bottom-left

    // A quiet, light surface with a faint brand-blue wash at the top.
    NSGradient(starting: NSColor(red: 0.985, green: 0.988, blue: 0.996, alpha: 1),
               ending: NSColor(red: 0.925, green: 0.937, blue: 0.965, alpha: 1))!
        .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, centerY: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style
        ]
        let measured = (string as NSString).size(withAttributes: attributes)
        (string as NSString).draw(in: NSRect(x: 0, y: flip(centerY) - measured.height / 2, width: width, height: measured.height),
                                  withAttributes: attributes)
    }

    text("Drag MacRemote into Applications", size: 20, weight: .semibold,
         color: NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1), centerY: 52)

    // Arrow between the two icons, in the icon's blue.
    let blue = NSColor(red: 0.13, green: 0.40, blue: 0.92, alpha: 1)
    let startX = appCenter.x + 84, endX = applicationsCenter.x - 84, y = flip(appCenter.y)
    let shaft = NSBezierPath()
    shaft.move(to: NSPoint(x: startX, y: y))
    shaft.line(to: NSPoint(x: endX - 6, y: y))
    shaft.lineWidth = 5
    shaft.lineCapStyle = .round
    let dashes: [CGFloat] = [0.1, 12]
    shaft.setLineDash(dashes, count: 2, phase: 0)
    blue.withAlphaComponent(0.55).setStroke()
    shaft.stroke()
    let head = NSBezierPath()
    head.move(to: NSPoint(x: endX - 16, y: y + 13))
    head.line(to: NSPoint(x: endX, y: y))
    head.line(to: NSPoint(x: endX - 16, y: y - 13))
    head.lineWidth = 5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    blue.setStroke()
    head.stroke()

    // Gatekeeper hint for the first open; the app isn't notarized.
    text("First open: if macOS says it can't check MacRemote, open System Settings › Privacy & Security",
         size: 11.5, weight: .regular, color: NSColor(red: 0.38, green: 0.38, blue: 0.42, alpha: 1), centerY: 360)
    text("and click Open Anyway. You only need to do this once.",
         size: 11.5, weight: .regular, color: NSColor(red: 0.38, green: 0.38, blue: 0.42, alpha: 1), centerY: 377)

    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let folder = CommandLine.arguments[1]
draw(scale: 1, to: "\(folder)/background.png")
draw(scale: 2, to: "\(folder)/background@2x.png")
