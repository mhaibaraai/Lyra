import AppKit
import QuartzCore

final class KaraokeLineLayer: CALayer {
    private final class SegmentLayer: CALayer {
        private let contentHost = CALayer()
        let dim = CATextLayer()
        let lit = CATextLayer()
        let verticalDim = VerticalGlyphLayer()
        let verticalLit = VerticalGlyphLayer()
        let maskLayer = CALayer()
        private(set) var charCount = 0
        private var usesHorizontalSweep = true

        override init() {
            super.init()
            addSublayer(contentHost)
            contentHost.addSublayer(dim)
            contentHost.addSublayer(lit)
            contentHost.addSublayer(verticalDim)
            contentHost.addSublayer(verticalLit)
            maskLayer.backgroundColor = NSColor.black.cgColor
        }

        override init(layer: Any) { super.init(layer: layer) }
        required init?(coder: NSCoder) { nil }

        func configure(
            segment: WrappedSegment,
            font: NSFont,
            style: DesktopStyle,
            lightGlass: Bool,
            secondary: Bool,
            scale: CGFloat,
            animated: Bool,
            paused: Bool,
            rotatedVertical: Bool,
            lineStart: Double,
            lineDuration: Double,
            elapsed: Double
        ) {
            let vertical = style.vertical
            let uprightVertical = vertical && !rotatedVertical
            usesHorizontalSweep = !uprightVertical
            charCount = max(1, segment.text.count)

            let inks = style.resolvedInks(lightGlass: lightGlass)
            let pt = font.pointSize

            // Keep container shadow off so text never suffers double-blur haloing.
            shadowOpacity = 0
            shadowRadius = 0
            shadowOffset = .zero

            let verticalLayout: VerticalTextLayout?
            if uprightVertical {
                let layout = VerticalTextLayout.build(segment.text, font: font)
                verticalLayout = layout
                bounds = CGRect(origin: .zero, size: layout.size)
                contentHost.transform = CATransform3DIdentity
                contentHost.bounds = bounds
                contentHost.position = CGPoint(x: bounds.width / 2, y: bounds.height / 2)

                dim.isHidden = true
                lit.isHidden = true
                lit.mask = nil

                verticalDim.isHidden = !animated
                verticalLit.isHidden = false
                verticalDim.frame = contentHost.bounds
                verticalLit.frame = contentHost.bounds
                verticalDim.update(
                    layout: layout, font: font,
                    color: (secondary ? inks.subtitle : inks.pending).native,
                    scale: scale
                )
                verticalLit.update(
                    layout: layout, font: font,
                    color: (secondary ? inks.subtitle : inks.sung).native,
                    scale: scale
                )
                for layer in [verticalDim, verticalLit] {
                    style.applyTextShadow(to: layer, lightGlass: lightGlass, pointSize: pt)
                }
                verticalLit.mask = maskLayer
            } else {
                verticalLayout = nil
                let measured = (segment.text as NSString).size(withAttributes: [.font: font])
                let rawW = ceil(measured.width) + 4
                let rawH = ceil(measured.height) + 2

                if rotatedVertical {
                    bounds = CGRect(x: 0, y: 0, width: rawH, height: rawW)
                    contentHost.transform = CATransform3DIdentity
                    contentHost.bounds = CGRect(x: 0, y: 0, width: rawW, height: rawH)
                    contentHost.position = CGPoint(x: rawH / 2, y: rawW / 2)
                    contentHost.transform = CATransform3DMakeRotation(-.pi / 2, 0, 0, 1)
                } else {
                    bounds = CGRect(x: 0, y: 0, width: rawW, height: rawH)
                    contentHost.transform = CATransform3DIdentity
                    contentHost.bounds = bounds
                    contentHost.position = CGPoint(x: rawW / 2, y: rawH / 2)
                }

                verticalDim.isHidden = true
                verticalLit.isHidden = true
                verticalLit.mask = nil

                for layer in [dim, lit] {
                    let color = secondary ? inks.subtitle : (layer === dim ? inks.pending : inks.sung)
                    layer.string = NSAttributedString(
                        string: segment.text,
                        attributes: [.font: font, .foregroundColor: color.native]
                    )
                    layer.contentsScale = scale
                    layer.alignmentMode = .center
                    layer.frame = contentHost.bounds
                    style.applyTextShadow(to: layer, lightGlass: lightGlass, pointSize: pt)
                }
                dim.isHidden = !animated
                lit.isHidden = false
                lit.mask = maskLayer
            }

            maskLayer.removeAllAnimations()
            maskLayer.anchorPoint = CGPoint(x: 0, y: 1)
            maskLayer.position = CGPoint(x: 0, y: contentHost.bounds.height)
            maskLayer.bounds = contentHost.bounds
            guard animated else { return }

            animate(
                segment: segment,
                font: font,
                verticalLayout: verticalLayout,
                lineStart: lineStart,
                lineDuration: lineDuration,
                elapsed: elapsed,
                paused: paused
            )
        }

        func setPreviewRatio(_ ratio: CGFloat) {
            maskLayer.removeAllAnimations()
            let clamped = min(max(0, ratio), 1)
            if usesHorizontalSweep {
                maskLayer.bounds.size.width = contentHost.bounds.width * clamped
            } else {
                maskLayer.bounds.size.height = contentHost.bounds.height * clamped
            }
        }

        var hasSweepAnimation: Bool { maskLayer.animation(forKey: "sweep") != nil }

        private func animate(
            segment: WrappedSegment,
            font: NSFont,
            verticalLayout: VerticalTextLayout?,
            lineStart: Double,
            lineDuration: Double,
            elapsed: Double,
            paused: Bool
        ) {
            let uprightVertical = verticalLayout != nil
            let ct = CTLineCreateWithAttributedString(
                NSAttributedString(string: segment.text, attributes: [.font: font]))
            var times: [Double] = [0]
            var positions: [Double] = [0]
            var index = 0
            let totalIndex = uprightVertical ? max(1, segment.text.count) : max(1, segment.text.utf16.count)
            let extent = uprightVertical ? contentHost.bounds.height : contentHost.bounds.width

            func position(for idx: Int) -> Double {
                if let verticalLayout {
                    return Double(verticalLayout.yOffset(forCharIndex: idx))
                }
                if idx <= 0 { return 0 }
                if idx >= totalIndex { return extent }
                return 2 + CTLineGetOffsetForStringIndex(ct, idx, nil)
            }

            func add(_ t: Double) {
                let k = max(times.last ?? 0, min(1, (t - lineStart) / lineDuration))
                times.append(k)
                positions.append(position(for: index))
            }

            for word in segment.words {
                add(word.start)
                index += uprightVertical ? word.text.count : word.text.utf16.count
                add(word.end)
            }
            times.append(1)
            positions.append(extent)

            let clampedElapsed = min(max(0, elapsed), lineDuration)
            if paused {
                let progress = clampedElapsed / lineDuration
                let targetExtent = Self.interpolatedPosition(at: progress, times: times, positions: positions)
                if uprightVertical {
                    maskLayer.bounds.size.height = targetExtent
                } else {
                    maskLayer.bounds.size.width = targetExtent
                }
                return
            }

            let animation = CAKeyframeAnimation(keyPath: uprightVertical ? "bounds.size.height" : "bounds.size.width")
            animation.keyTimes = times.map { NSNumber(value: $0) }
            animation.values = positions.map { NSNumber(value: $0) }
            animation.duration = lineDuration
            animation.timeOffset = 0
            animation.beginTime = maskLayer.convertTime(CACurrentMediaTime(), from: nil) - clampedElapsed
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            maskLayer.add(animation, forKey: "sweep")
        }

        private static func interpolatedPosition(at k: Double, times: [Double], positions: [Double]) -> CGFloat {
            guard !times.isEmpty, times.count == positions.count else { return 0 }
            if k <= times[0] { return CGFloat(positions[0]) }
            for i in 1..<times.count where k <= times[i] {
                let t0 = times[i - 1]
                let t1 = times[i]
                let p0 = positions[i - 1]
                let p1 = positions[i]
                if t1 <= t0 { return CGFloat(p1) }
                let ratio = (k - t0) / (t1 - t0)
                return CGFloat(p0 + (p1 - p0) * ratio)
            }
            return CGFloat(positions[positions.count - 1])
        }
    }

    private var segments: [SegmentLayer] = []
    private var activeCount = 0
    private(set) var renderedText = ""
    private(set) var usedRotatedVertical = false
    var hasActiveSweepAnimation: Bool { segments.prefix(activeCount).contains(where: \.hasSweepAnimation) }

    override init() {
        super.init()
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    static func containsCJK(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xAC00...0xD7AF, 0xF900...0xFAFF:
                return true
            default:
                continue
            }
        }
        return false
    }

    func configure(
        _ line: Line,
        style: DesktopStyle,
        secondary: Bool,
        limit: CGFloat,
        scale: CGFloat,
        elapsed: Double,
        lightGlass: Bool = false,
        paused: Bool = false,
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) {
        let vertical = style.vertical
        let rotatedVertical = vertical && !Self.containsCJK(line.text)
        let uprightVertical = vertical && !rotatedVertical
        usedRotatedVertical = rotatedVertical

        let originalSize = secondary ? max(12, style.size * 0.72) : style.size
        let initialFont = style.font(originalSize)
        let maxExtent = max(1, limit - 12)
        let maxLines = secondary ? 2 : 3

        func measureExtent(_ text: String, font: NSFont) -> CGFloat {
            if uprightVertical {
                return VerticalTextLayout.build(text, font: font).size.height
            }
            return (text as NSString).size(withAttributes: [.font: font]).width + 4
        }

        let wrapped = LyricWrap.wrap(line, maxExtent: maxExtent, maxLines: maxLines) {
            measureExtent($0, font: initialFont)
        }

        let widest = wrapped.map { measureExtent($0.text, font: initialFont) }.max() ?? 1
        var fittedSize = max(1, originalSize * min(1, maxExtent / max(1, widest)))
        var font = style.font(fittedSize)
        var actualWidest = wrapped.map { measureExtent($0.text, font: font) }.max() ?? 0
        var attempts = 0
        while actualWidest > maxExtent && fittedSize > 4 && attempts < 4 {
            fittedSize = max(4, fittedSize * (maxExtent / actualWidest) * 0.98)
            font = style.font(fittedSize)
            actualWidest = wrapped.map { measureExtent($0.text, font: font) }.max() ?? 0
            attempts += 1
        }

        let animated = style.karaoke && !secondary && line.words.count > 1 && !reduceMotion
        let lineDuration = max(line.end - line.start, 0.01)

        while segments.count < wrapped.count {
            let seg = SegmentLayer()
            addSublayer(seg)
            segments.append(seg)
        }

        activeCount = wrapped.count
        renderedText = line.text
        for (idx, segLayer) in segments.enumerated() {
            guard idx < wrapped.count else {
                segLayer.isHidden = true
                continue
            }
            segLayer.isHidden = false
            segLayer.configure(
                segment: wrapped[idx],
                font: font,
                style: style,
                lightGlass: lightGlass,
                secondary: secondary,
                scale: scale,
                animated: animated,
                paused: paused,
                rotatedVertical: rotatedVertical,
                lineStart: line.start,
                lineDuration: lineDuration,
                elapsed: elapsed
            )
        }

        layoutSegments(vertical: vertical, align: style.align, fontSize: fittedSize)
    }

    func preview(vertical: Bool) {
        let active = segments.prefix(activeCount)
        guard active.contains(where: \.hasSweepAnimation) else { return }
        let total = max(1, active.reduce(0) { $0 + $1.charCount })
        let target = Double(total) * 0.52
        var cursor = 0.0
        for seg in active {
            let len = Double(seg.charCount)
            let ratio: CGFloat
            if cursor + len <= target {
                ratio = 1
            } else if cursor >= target {
                ratio = 0
            } else {
                ratio = CGFloat((target - cursor) / len)
            }
            seg.setPreviewRatio(ratio)
            cursor += len
        }
    }

    private func layoutSegments(vertical: Bool, align: Int, fontSize: Double) {
        let active = Array(segments.prefix(activeCount))
        guard !active.isEmpty else {
            bounds = .zero
            return
        }
        let gap = vertical ? max(3, round(CGFloat(fontSize) * 0.16)) : max(1, round(CGFloat(fontSize) * 0.08))

        if vertical {
            let totalWidth = active.reduce(CGFloat(0)) { $0 + $1.bounds.width } + gap * CGFloat(active.count - 1)
            let totalHeight = active.map(\.bounds.height).max() ?? 0
            bounds = CGRect(x: 0, y: 0, width: totalWidth, height: totalHeight)
            var right = totalWidth
            for seg in active {
                let w = seg.bounds.width
                let h = seg.bounds.height
                // Wrapped columns of a vertical lyric always share the same top reading edge.
                let y = totalHeight - h / 2
                seg.position = CGPoint(x: right - w / 2, y: y)
                right -= w + gap
            }
        } else {
            let totalWidth = active.map(\.bounds.width).max() ?? 0
            let totalHeight = active.reduce(CGFloat(0)) { $0 + $1.bounds.height } + gap * CGFloat(active.count - 1)
            bounds = CGRect(x: 0, y: 0, width: totalWidth, height: totalHeight)
            var top = totalHeight
            for seg in active {
                let w = seg.bounds.width
                let h = seg.bounds.height
                let x = w / 2 + (totalWidth - w) * CGFloat(align) / 2
                seg.position = CGPoint(x: x, y: top - h / 2)
                top -= h + gap
            }
        }
    }
}
