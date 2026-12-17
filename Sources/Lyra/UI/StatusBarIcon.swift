import AppKit

/// Vector renderer for Lyra's macOS menu bar template icon.
/// Traces the app icon's exact geometric composition—faceted crystal wing,
/// eighth note seated across the primary lyric bar, secondary bar, and sparkle—
/// into a transparent-background monochrome template with native alpha hierarchy.
enum StatusBarIcon {
    static let defaultSize = NSSize(width: 18, height: 18)

    static func makeImage(size: NSSize = defaultSize) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            draw(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Lyra"
        return image
    }

    static func draw(in rect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        // Map the 24x24 design grid tightly into rect so the silhouette feels balanced at 18x18pt.
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scaleX(by: rect.width / 22.0, yBy: rect.height / 22.0)
        transform.translateX(by: -1.2, yBy: -1.0)
        transform.concat()

        // Isolate destination-clear cutouts (note-head halo and wing facet crease) inside a transparency layer.
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }

        drawLyricBars()
        cutNoteHeadHalo(in: ctx)
        drawWingWithFacetCrease(in: ctx)
        drawEighthNote()
        drawSparkle()
    }

    /// Converts top-left 24x24 design coordinates into AppKit bottom-left y-up coordinates.
    private static func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        NSPoint(x: x, y: 24.0 - y)
    }

    private static func drawLyricBars() {
        NSColor(calibratedWhite: 0, alpha: 0.35).setFill()
        NSBezierPath(
            roundedRect: NSRect(x: 5.8, y: 24.0 - 22.1, width: 12.4, height: 1.7),
            xRadius: 0.85,
            yRadius: 0.85
        ).fill()

        NSColor(calibratedWhite: 0, alpha: 0.55).setFill()
        NSBezierPath(
            roundedRect: NSRect(x: 2.0, y: 24.0 - 19.1, width: 20.0, height: 2.7),
            xRadius: 1.35,
            yRadius: 1.35
        ).fill()
    }

    private static func cutNoteHeadHalo(in ctx: CGContext) {
        ctx.setBlendMode(.clear)
        let cutout = makeNoteHeadPath()
        cutout.lineWidth = 1.5
        cutout.stroke()
        cutout.fill()
        ctx.setBlendMode(.normal)
    }

    private static func drawWingWithFacetCrease(in ctx: CGContext) {
        NSColor.black.setFill()
        let wing = NSBezierPath()
        wing.move(to: pt(18.2, 14.9))
        wing.line(to: pt(13.2, 12.1))
        wing.line(to: pt(11.6, 9.5))
        wing.line(to: pt(13.3, 6.0))
        wing.line(to: pt(20.7, 2.0))
        wing.line(to: pt(19.6, 4.5))
        wing.line(to: pt(16.9, 5.6))
        wing.line(to: pt(19.6, 5.2))
        wing.line(to: pt(18.5, 7.1))
        wing.line(to: pt(16.5, 7.9))
        wing.line(to: pt(17.8, 8.1))
        wing.line(to: pt(16.6, 9.6))
        wing.line(to: pt(18.2, 14.9))
        wing.close()
        wing.fill()

        ctx.setBlendMode(.clear)
        let rib = NSBezierPath()
        rib.move(to: pt(17.9, 14.3))
        rib.line(to: pt(14.5, 9.2))
        rib.line(to: pt(19.6, 3.0))
        rib.lineWidth = 0.8
        rib.lineCapStyle = .round
        rib.lineJoinStyle = .round
        rib.stroke()
        ctx.setBlendMode(.normal)
    }

    private static func makeNoteHeadPath() -> NSBezierPath {
        let head = NSBezierPath(ovalIn: NSRect(x: -1.95, y: -1.4, width: 3.9, height: 2.8))
        let transform = NSAffineTransform()
        transform.translateX(by: 17.4, yBy: 24.0 - 16.6)
        transform.rotate(byDegrees: 30)
        head.transform(using: transform as AffineTransform)
        return head
    }

    private static func drawEighthNote() {
        NSColor.black.setFill()
        makeNoteHeadPath().fill()

        let stemAndFlag = NSBezierPath()
        stemAndFlag.move(to: pt(18.25, 16.2))
        stemAndFlag.line(to: pt(18.25, 8.6))
        stemAndFlag.curve(to: pt(19.35, 8.4), controlPoint1: pt(18.25, 8.2), controlPoint2: pt(18.9, 8.1))
        stemAndFlag.curve(to: pt(21.8, 12.4), controlPoint1: pt(20.75, 9.8), controlPoint2: pt(22.15, 11.1))
        stemAndFlag.curve(to: pt(20.85, 14.65), controlPoint1: pt(21.65, 13.4), controlPoint2: pt(21.25, 14.2))
        stemAndFlag.curve(to: pt(20.7, 12.1), controlPoint1: pt(21.0, 13.7), controlPoint2: pt(21.0, 12.8))
        stemAndFlag.curve(to: pt(19.2, 10.7), controlPoint1: pt(20.4, 11.4), controlPoint2: pt(19.8, 10.9))
        stemAndFlag.line(to: pt(19.2, 16.2))
        stemAndFlag.close()
        stemAndFlag.fill()
    }

    private static func drawSparkle() {
        NSColor.black.setFill()
        let sparkle = NSBezierPath()
        let cx: CGFloat = 21.45
        let cy: CGFloat = 7.35
        let r: CGFloat = 1.55
        let c = r * 0.28
        sparkle.move(to: pt(cx, cy - r))
        sparkle.curve(to: pt(cx + r, cy), controlPoint1: pt(cx + c, cy - c), controlPoint2: pt(cx + c, cy - c))
        sparkle.curve(to: pt(cx, cy + r), controlPoint1: pt(cx + c, cy + c), controlPoint2: pt(cx + c, cy + c))
        sparkle.curve(to: pt(cx - r, cy), controlPoint1: pt(cx - c, cy + c), controlPoint2: pt(cx - c, cy + c))
        sparkle.curve(to: pt(cx, cy - r), controlPoint1: pt(cx - c, cy - c), controlPoint2: pt(cx - c, cy - c))
        sparkle.close()
        sparkle.fill()
    }
}
