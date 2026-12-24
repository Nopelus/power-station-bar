import AppKit

/// A flat battery in the proportions of the system one, with a fill that follows the real level.
public enum BatteryIcon {
    private static let size = NSSize(width: 26, height: 13)
    private static let body = NSRect(x: 0.5, y: 0.5, width: 22, height: 12)
    private static let terminal = NSRect(x: 23.6, y: 4.5, width: 1.6, height: 4)

    /// `level` is 0–100 %, nil when unknown. `sweep` is 0–1, the place of the light that runs through the battery
    /// while the app is connecting.
    public static func image(level: Double?, isCharging: Bool, isLow: Bool, sweep: Double? = nil) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            // A template image has no colors of its own, so the red one draws its outline in the label color.
            let ink = isLow ? NSColor.labelColor : .black
            drawOutline(ink)
            if let level {
                // An old level steps back behind the light.
                let color = isLow ? NSColor.systemRed : ink
                drawFill(min(max(level / 100, 0), 1), color: sweep == nil ? color : color.withAlphaComponent(0.35))
            }
            if let sweep { drawSweep(sweep, color: ink) }
            if isCharging { drawBolt(ink) }
            return true
        }
        image.isTemplate = !isLow
        return image
    }

    private static func drawOutline(_ ink: NSColor) {
        ink.withAlphaComponent(0.45).setStroke()
        NSBezierPath(roundedRect: body, xRadius: 3.8, yRadius: 3.8).stroke()
        ink.withAlphaComponent(0.5).setFill()
        NSBezierPath(roundedRect: terminal, xRadius: 0.8, yRadius: 0.8).fill()
    }

    private static func drawFill(_ part: Double, color: NSColor) {
        guard part > 0 else { return }
        let full = body.insetBy(dx: 2, dy: 2)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: full, xRadius: 2.2, yRadius: 2.2).addClip()
        color.setFill()
        // At least a visible sliver while anything is left.
        NSRect(x: full.minX, y: full.minY, width: max(1.5, full.width * part), height: full.height).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawSweep(_ place: Double, color: NSColor) {
        let full = body.insetBy(dx: 2, dy: 2), width = 14.0
        let light = NSRect(
            x: full.minX - width + place * (full.width + width), y: full.minY, width: width, height: full.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: full, xRadius: 2.2, yRadius: 2.2).addClip()
        let clear = color.withAlphaComponent(0)
        NSGradient(colors: [clear, color.withAlphaComponent(0.8), clear])?.draw(in: light, angle: 0)
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawBolt(_ ink: NSColor) {
        let corners = [(1.2, 5.6), (-3.6, -0.8), (-0.5, -0.8), (-1.2, -5.6), (3.6, 0.8), (0.5, 0.8)]
            .map { NSPoint(x: body.midX + $0.0, y: body.midY + $0.1) }
        let bolt = NSBezierPath()
        bolt.move(to: corners[0])
        corners.dropFirst().forEach(bolt.line)
        bolt.close()
        bolt.lineJoinStyle = .round
        bolt.lineWidth = 2.6

        // A gap around the bolt keeps it readable on any fill.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .destinationOut
        NSColor.black.set()
        bolt.stroke()
        bolt.fill()
        NSGraphicsContext.restoreGraphicsState()
        ink.setFill()
        bolt.fill()
    }
}
