import AppKit
import QuartzCore

/// Lightweight 3-dot lead-in cue shown briefly before singing starts after a long intro or interlude.
final class CueDotsLayer: CALayer {
    private let dots: [CAShapeLayer] = (0..<3).map { _ in CAShapeLayer() }

    override init() {
        super.init()
        for dot in dots { addSublayer(dot) }
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func configure(
        style: DesktopStyle,
        scale: CGFloat,
        total: Double,
        remaining: Double,
        lightGlass: Bool = false,
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) {
        let vertical = style.vertical
        let diameter = max(7, round(CGFloat(style.size) * 0.28))
        let spacing = round(diameter * 1.15)
        let padding: CGFloat = 6

        let count = CGFloat(dots.count)
        let width = vertical ? diameter + padding * 2 : diameter * count + spacing * (count - 1) + padding * 2
        let height = vertical ? diameter * count + spacing * (count - 1) + padding * 2 : diameter + padding * 2
        bounds = CGRect(x: 0, y: 0, width: width, height: height)

        let duration = max(total, 0.05)
        let elapsed = min(max(0, duration - remaining), duration)
        let animated = !reduceMotion

        let inks = style.resolvedInks(lightGlass: lightGlass)
        let circle = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: diameter, height: diameter), transform: nil)
        let dimColor = inks.pending.native.cgColor
        let litColor = inks.sung.native.cgColor

        for (index, dot) in dots.enumerated() {
            dot.removeAllAnimations()
            dot.path = circle
            dot.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            dot.contentsScale = scale
            dot.strokeColor = nil
            dot.lineWidth = 0
            style.applyTextShadow(to: dot, lightGlass: lightGlass, pointSize: CGFloat(style.size))

            let offset = padding + diameter / 2 + CGFloat(index) * (diameter + spacing)
            dot.position =
                vertical
                ? CGPoint(x: width / 2, y: height - offset)
                : CGPoint(x: offset, y: height / 2)

            let startFraction = Double(index) / Double(dots.count)
            let peakFraction = min(1, startFraction + 0.16)
            let settleFraction = min(1, startFraction + 0.32)

            if !animated {
                let threshold = duration * startFraction
                dot.fillColor = elapsed >= threshold ? litColor : dimColor
                dot.transform = CATransform3DIdentity
                continue
            }

            let startTime = dot.convertTime(CACurrentMediaTime(), from: nil) - elapsed
            dot.fillColor = litColor
            let colorAnim = CAKeyframeAnimation(keyPath: "fillColor")
            colorAnim.values = [dimColor, dimColor, litColor, litColor]
            colorAnim.keyTimes = [
                0,
                NSNumber(value: startFraction),
                NSNumber(value: peakFraction),
                1,
            ]
            colorAnim.duration = duration
            colorAnim.timeOffset = 0
            colorAnim.beginTime = startTime
            colorAnim.fillMode = .both
            colorAnim.isRemovedOnCompletion = false
            dot.add(colorAnim, forKey: "cueColor")

            let scaleAnim = CAKeyframeAnimation(keyPath: "transform.scale")
            scaleAnim.values = [0.84, 0.84, 1.14, 1.0, 1.0]
            scaleAnim.keyTimes = [
                0,
                NSNumber(value: startFraction),
                NSNumber(value: peakFraction),
                NSNumber(value: settleFraction),
                1,
            ]
            scaleAnim.duration = duration
            scaleAnim.timeOffset = 0
            scaleAnim.beginTime = startTime
            scaleAnim.fillMode = .both
            scaleAnim.isRemovedOnCompletion = false
            dot.add(scaleAnim, forKey: "cueScale")
        }
    }
}
