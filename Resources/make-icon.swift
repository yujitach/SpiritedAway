// Draws the app icon: the menu bar ghost, in white on a night-sky tile.
// Run through make-icon.sh; not part of the app target.
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments[1])

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func bitmap(_ pixels: Int, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        .retagging(with: .sRGB)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func icon(_ pixels: Int) -> NSBitmapImageRep {
    let u = CGFloat(pixels) / 1024  // Apple's grid: an 824-point tile on a 1024 canvas

    // The ghost, recolored; its eyes stay cut out.
    let ghostSize = 720 * u
    let ghost = bitmap(pixels) {
        // The drawing's center is (9, 8.75) on its 18 × 18 grid.
        let rect = NSRect(x: 512 * u - ghostSize / 2, y: 512 * u - ghostSize * 8.75 / 18,
                          width: ghostSize, height: ghostSize)
        GhostIcon.make(size: ghostSize).draw(in: rect)
        NSGraphicsContext.current!.compositingOperation = .sourceAtop
        NSGradient(starting: color(0xC9CEF5), ending: color(0xFFFFFF))!.draw(in: rect, angle: 90)
    }
    let ghostImage = NSImage(size: NSSize(width: pixels, height: pixels))
    ghostImage.addRepresentation(ghost)

    return bitmap(pixels) {
        let tile = NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u),
                                xRadius: 185 * u, yRadius: 185 * u)
        NSGradient(starting: color(0x1B1B45), ending: color(0x5A55B5))!.draw(in: tile, angle: 90)

        let glow = NSShadow()
        glow.shadowColor = color(0xB9BEFF, 0.6)
        glow.shadowBlurRadius = 60 * u
        glow.set()
        ghostImage.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    }
}

try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try icon(points * scale).representation(using: .png, properties: [:])!
            .write(to: outDir.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: outDir.appendingPathComponent("Contents.json"))
