import AppKit

enum KeyboardIcon {
    /// Two fixed-size template images keep adjacent items still when the state changes.
    static func image(locked: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 24, height: 18), flipped: false) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.saveGState()
            defer { c.restoreGState() }
            c.setStrokeColor(NSColor.black.cgColor)
            c.setFillColor(NSColor.black.cgColor)
            func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                     _ radius: CGFloat) -> CGPath {
                CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                       cornerWidth: radius, cornerHeight: radius, transform: nil)
            }

            c.setLineWidth(1.5)
            c.addPath(box(1.75, 2.75, 20.5, 12.5, 2.5))
            c.strokePath()
            for y: CGFloat in [10.5, 7.5] {
                for i in 0..<(locked ? 4 : 6) {
                    c.addPath(box(3.5 + CGFloat(i) * 3, y, 2, 2, 0.55))
                }
            }
            c.addPath(box(6.5, 5, locked ? 6 : 11, 1.5, 0.65))
            c.fillPath()

            if locked {
                // Carve out a transparent halo so the badge also works in dark mode.
                c.setBlendMode(.clear)
                c.addPath(box(13, 0, 11, 8.5, 2.5))
                c.addPath(box(14, 3, 9, 10, 4.4))
                c.fillPath()
                c.setBlendMode(.normal)
                c.addPath(box(16, 4, 5, 7.5, 2.5))
                c.strokePath()
                c.addPath(box(14, 0.5, 9, 7, 1.6))
                c.fillPath()
                c.setBlendMode(.clear)
                c.addPath(box(17.75, 2.75, 1.5, 2.5, 0.75))
                c.fillPath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
