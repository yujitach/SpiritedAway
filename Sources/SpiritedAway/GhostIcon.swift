import AppKit

/// A monochrome ghost drawn as a template image, so macOS tints it to match
/// the menu bar (black on light, white on dark).
enum GhostIcon {
    static func make(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width / 18  // design grid is 18 × 18, y pointing up
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * s, y: y * s) }

            let body = NSBezierPath()
            // Domed head.
            body.move(to: p(2.5, 9.5))
            body.appendArc(withCenter: p(9, 9.5), radius: 6.5 * s,
                           startAngle: 180, endAngle: 0, clockwise: true)
            // Right side down to the wavy hem.
            body.line(to: p(15.5, 1.5))
            // Wavy hem: three scallops going right to left.
            let xs: [CGFloat] = [15.5, 13.33, 11.17, 9, 6.83, 4.67, 2.5]
            for i in 1..<xs.count {
                let y: CGFloat = i % 2 == 1 ? 3.8 : 1.5
                let prevY: CGFloat = i % 2 == 1 ? 1.5 : 3.8
                let midX = (xs[i - 1] + xs[i]) / 2
                body.curve(to: p(xs[i], y),
                           controlPoint1: p(midX, prevY),
                           controlPoint2: p(midX, y))
            }
            body.close()

            // Eyes are cut out of the body.
            body.appendOval(in: NSRect(x: 5.6 * s, y: 8.6 * s, width: 2.2 * s, height: 3.0 * s))
            body.appendOval(in: NSRect(x: 10.2 * s, y: 8.6 * s, width: 2.2 * s, height: 3.0 * s))
            body.windingRule = .evenOdd

            NSColor.black.setFill()
            body.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Spirited Away"
        return image
    }
}
