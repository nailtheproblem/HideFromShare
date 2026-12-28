import AppKit

/// Vector artwork shared by the small control and the macOS icon.
enum Brand {
    @MainActor static let mark = artwork(size: 96, inset: false)

    static func artwork(size: CGFloat, inset: Bool) -> NSImage {
        let dimensions = CGSize(width: size, height: size)
        return NSImage(size: dimensions, flipped: false) { box in
            let context = NSGraphicsContext.current!.cgContext
            context.saveGState()
            defer { context.restoreGState() }
            let margin = inset ? box.width * 0.10 : 0
            context.translateBy(x: margin, y: margin)
            let unit = (box.width - 2 * margin) / 100
            context.scaleBy(x: unit, y: unit)
            let base = NSBezierPath(roundedRect: NSMakeRect(0, 0, 100, 100), xRadius: 23, yRadius: 23)
            let blue = NSColor(srgbRed: 0.13, green: 0.33, blue: 0.95, alpha: 1)
            context.saveGState()
            if inset { context.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: NSColor.black.withAlphaComponent(0.22).cgColor) }
            blue.setFill()
            base.fill()
            context.restoreGState()
            base.addClip()
            let sky = NSColor(srgbRed: 0.18, green: 0.68, blue: 1, alpha: 1)
            let violet = NSColor(srgbRed: 0.27, green: 0.21, blue: 0.88, alpha: 1)
            NSGradient(colors: [sky, blue, violet])?.draw(in: base, angle: -65)
            let rear = NSBezierPath(roundedRect: NSMakeRect(14, 37, 60, 42), xRadius: 9, yRadius: 9)
            NSColor.white.withAlphaComponent(0.44).setFill()
            rear.fill()
            let card = NSBezierPath(roundedRect: NSMakeRect(24, 21, 62, 47), xRadius: 10, yRadius: 10)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: NSColor.black.withAlphaComponent(0.17).cgColor)
            NSColor.white.setFill()
            card.fill()
            context.restoreGState()
            let eye = NSBezierPath()
            eye.move(to: NSPoint(x: 35, y: 44.5))
            eye.curve(to: NSPoint(x: 75, y: 44.5), controlPoint1: NSPoint(x: 46, y: 62), controlPoint2: NSPoint(x: 64, y: 62))
            eye.curve(to: NSPoint(x: 35, y: 44.5), controlPoint1: NSPoint(x: 64, y: 27), controlPoint2: NSPoint(x: 46, y: 27))
            blue.setFill()
            eye.fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSMakeRect(48, 37.5, 14, 14)).fill()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 40, y: 59.5))
            line.line(to: NSPoint(x: 70, y: 29.5))
            line.lineCapStyle = .round
            line.lineWidth = 10
            NSColor.white.setStroke()
            line.stroke()
            line.lineWidth = 5
            blue.setStroke()
            line.stroke()
            return true
        }
    }
}
