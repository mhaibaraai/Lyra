import AppKit

@MainActor
final class LyricCanvas: NSView {
    static let pausedOpacityMultiplier: CGFloat = 0.72

    let main = KaraokeLineLayer()
    let subtitle = KaraokeLineLayer()
    let cue = CueDotsLayer()

    private let shadowLayer = CALayer()
    private let backdropView = NSVisualEffectView()
    private let tintLayer = CALayer()
    private let textHost = NSView()

    var renderSample: (() -> Void)?
    var onDragStart: (() -> Void)?
    var moved: (() -> Void)?
    var forcedLightAppearance: Bool?
    private var lastStyle = DesktopStyle()

    var activeMainText: String? { main.isHidden ? nil : main.renderedText }

    override func layout() {
        super.layout()
        textHost.frame = bounds
        renderSample?()
    }

    init(frame: NSRect, blendingMode: NSVisualEffectView.BlendingMode = .behindWindow) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = false

        shadowLayer.isHidden = true
        layer?.addSublayer(shadowLayer)

        backdropView.blendingMode = blendingMode
        backdropView.state = .active
        backdropView.wantsLayer = true
        backdropView.layer?.masksToBounds = true
        backdropView.layer?.borderWidth = 1
        backdropView.layer?.addSublayer(tintLayer)
        backdropView.isHidden = true
        addSubview(backdropView)

        textHost.frame = bounds
        textHost.autoresizingMask = [.width, .height]
        textHost.wantsLayer = true
        textHost.layer = CALayer()
        textHost.layer?.masksToBounds = false
        textHost.layer?.addSublayer(main)
        textHost.layer?.addSublayer(subtitle)
        textHost.layer?.addSublayer(cue)
        cue.isHidden = true
        addSubview(textHost)
    }
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var grabPoint: CGPoint?

    func cancelDrag() {
        grabPoint = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard moved != nil else { return }
        let area = activeArea(for: lastStyle)
        guard area.isEmpty || area.insetBy(dx: -8, dy: -8).contains(event.locationInWindow) else { return }
        onDragStart?()
        grabPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grabPoint else { return }
        let location = NSEvent.mouseLocation
        window?.setFrameOrigin(CGPoint(x: location.x - grabPoint.x, y: location.y - grabPoint.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard grabPoint != nil else { return }
        grabPoint = nil
        moved?()
    }

    var isLightAppearance: Bool {
        if let forcedLightAppearance { return forcedLightAppearance }
        return effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
    }

    func activeArea(for style: DesktopStyle) -> CGRect {
        if style.backdrop != .none && !backdropView.isHidden {
            return backdropView.frame
        }
        if !cue.isHidden { return cue.frame }
        var rect = main.frame
        if !subtitle.isHidden { rect = rect.union(subtitle.frame) }
        return rect
    }

    /// Measures and lays out a lyric line. When `tightMaxSpan` is non-nil (desktop overlay),
    /// tightly fits the window to the visible capsule (0pt extra shadow border for glass so
    /// native macOS window shadows render cleanly without rectangular clipping).
    @discardableResult
    func draw(
        _ line: Line,
        next: Line?,
        elapsed: Double,
        style: DesktopStyle,
        tightMaxSpan: CGFloat? = nil,
        backingScale: CGFloat? = nil,
        paused: Bool = false,
        convertScript: Bool = true
    ) -> CGSize {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        lastStyle = style
        alphaValue = paused ? max(0.2, style.opacity * Self.pausedOpacityMultiplier) : style.opacity
        main.isHidden = false
        cue.isHidden = true

        let hasGlass = style.backdrop != .none
        let lightGlass = style.backdrop == .adaptiveGlass && isLightAppearance
        let scale = backingScale ?? window?.backingScaleFactor ?? 2

        if let maxSpan = tightMaxSpan {
            return drawTight(
                line, next: next, elapsed: elapsed, style: style,
                hasGlass: hasGlass, lightGlass: lightGlass, scale: scale, maxSpan: maxSpan,
                paused: paused, convertScript: convertScript
            )
        }
        return drawInFixedBounds(
            line, next: next, elapsed: elapsed, style: style,
            hasGlass: hasGlass, lightGlass: lightGlass, scale: scale,
            paused: paused, convertScript: convertScript
        )
    }

    private func drawTight(
        _ line: Line,
        next: Line?,
        elapsed: Double,
        style: DesktopStyle,
        hasGlass: Bool,
        lightGlass: Bool,
        scale: CGFloat,
        maxSpan: CGFloat,
        paused: Bool,
        convertScript: Bool
    ) -> CGSize {
        let padX: CGFloat = style.vertical ? 14 : 22
        let padY: CGFloat = style.vertical ? 16 : 10
        // Glass uses native NSWindow shadow (0pt outer margin); bare text needs 4pt for text shadow.
        let outerMargin: CGFloat = hasGlass ? 0 : 4
        let boxPadX: CGFloat = hasGlass ? padX : 4
        let boxPadY: CGFloat = hasGlass ? padY : 4
        let alongPad = style.vertical ? (boxPadY + outerMargin) * 2 : (boxPadX + outerMargin) * 2
        let limit = max(60, maxSpan - alongPad)

        let displayLine = convertScript ? style.formatted(line) : line
        main.configure(
            displayLine, style: style, secondary: false, limit: limit, scale: scale, elapsed: elapsed,
            lightGlass: lightGlass, paused: paused)
        let sub = style.secondary(line, next) ?? ""
        subtitle.isHidden = sub.isEmpty
        if !sub.isEmpty {
            let subText = convertScript ? style.convert(sub) : sub
            let word = Word(start: 0, end: 1, text: subText)
            subtitle.configure(
                Line(start: 0, end: 1, words: [word]), style: style, secondary: true, limit: limit, scale: scale,
                elapsed: 0, lightGlass: lightGlass)
        }

        let gap = style.lineSpacing
        let contentW: CGFloat
        let contentH: CGFloat
        if style.vertical {
            contentW = main.bounds.width + (sub.isEmpty ? 0 : gap + subtitle.bounds.width)
            contentH = max(main.bounds.height, sub.isEmpty ? 0 : subtitle.bounds.height)
        } else {
            contentW = max(main.bounds.width, sub.isEmpty ? 0 : subtitle.bounds.width)
            contentH = main.bounds.height + (sub.isEmpty ? 0 : gap + subtitle.bounds.height)
        }

        let targetSize = CGSize(
            width: ceil(contentW + (boxPadX + outerMargin) * 2),
            height: ceil(contentH + (boxPadY + outerMargin) * 2)
        )
        textHost.frame = CGRect(origin: .zero, size: targetSize)

        let contentLeft = (targetSize.width - contentW) / 2
        let contentBottom = (targetSize.height - contentH) / 2
        let contentTop = contentBottom + contentH

        if style.vertical {
            main.position = CGPoint(
                x: contentLeft + contentW - main.bounds.width / 2,
                y: contentTop - main.bounds.height / 2
            )
            if !sub.isEmpty {
                subtitle.position = CGPoint(
                    x: contentLeft + subtitle.bounds.width / 2,
                    y: contentTop - subtitle.bounds.height / 2
                )
            }
        } else {
            let mainX = contentLeft + main.bounds.width / 2 + (contentW - main.bounds.width) * CGFloat(style.align) / 2
            main.position = CGPoint(x: mainX, y: contentTop - main.bounds.height / 2)
            if !sub.isEmpty {
                let subX =
                    contentLeft + subtitle.bounds.width / 2
                    + (contentW - subtitle.bounds.width) * CGFloat(style.align) / 2
                subtitle.position = CGPoint(x: subX, y: contentBottom + subtitle.bounds.height / 2)
            }
        }

        updateBackdrop(
            rect: CGRect(origin: .zero, size: targetSize),
            style: style,
            lightGlass: lightGlass,
            pill: false,
            embeddedShadow: false
        )
        return targetSize
    }

    private func drawInFixedBounds(
        _ line: Line,
        next: Line?,
        elapsed: Double,
        style: DesktopStyle,
        hasGlass: Bool,
        lightGlass: Bool,
        scale: CGFloat,
        paused: Bool,
        convertScript: Bool
    ) -> CGSize {
        let compact = bounds.width < 340
        let padX: CGFloat = style.vertical ? 14 : (compact ? 16 : 24)
        let padY: CGFloat = style.vertical ? 18 : 11
        let edgeMargin: CGFloat = hasGlass ? (style.vertical ? 28 : (compact ? 24 : 42)) : 16
        let fullLimit = max(40, (style.vertical ? bounds.height : bounds.width) - edgeMargin * 2)
        let limit = compact ? max(64, fullLimit * CGFloat(style.maxSpanRatio) / 0.90) : fullLimit

        let displayLine = convertScript ? style.formatted(line) : line
        main.configure(
            displayLine, style: style, secondary: false, limit: limit, scale: scale, elapsed: elapsed,
            lightGlass: lightGlass, paused: paused)
        let sub = style.secondary(line, next) ?? ""
        subtitle.isHidden = sub.isEmpty
        if !sub.isEmpty {
            let subText = convertScript ? style.convert(sub) : sub
            let word = Word(start: 0, end: 1, text: subText)
            subtitle.configure(
                Line(start: 0, end: 1, words: [word]), style: style, secondary: true, limit: limit, scale: scale,
                elapsed: 0, lightGlass: lightGlass)
        }

        let gap = style.lineSpacing
        let first = style.vertical ? main.bounds.width : main.bounds.height
        let second = sub.isEmpty ? 0 : (style.vertical ? subtitle.bounds.width : subtitle.bounds.height) + gap
        let center = style.vertical ? bounds.midX : bounds.midY
        if style.vertical {
            let blockHeight = sub.isEmpty ? main.bounds.height : max(main.bounds.height, subtitle.bounds.height)
            let blockTopFromTop = edgeMargin + (fullLimit - blockHeight) * Double(style.align) / 2
            for item in [main, subtitle] {
                let across = center + (item === main ? second : -first - (sub.isEmpty ? 0 : gap)) / 2
                let centerFromTop = blockTopFromTop + item.bounds.height / 2
                item.position = CGPoint(x: across, y: bounds.height - centerFromTop)
            }
        } else {
            for item in [main, subtitle] {
                let size = item.bounds.width
                let along = edgeMargin + size / 2 + (fullLimit - size) * Double(style.align) / 2
                let across = center + (item === main ? second : -first - (sub.isEmpty ? 0 : gap)) / 2
                item.position = CGPoint(x: along, y: across)
            }
        }

        var content = main.frame
        if !subtitle.isHidden { content = content.union(subtitle.frame) }
        let inset = content.insetBy(dx: -padX, dy: -padY).integral
        let clamped = inset.intersection(bounds.insetBy(dx: 6, dy: 6))
        let rect = clamped.isNull ? inset : clamped
        updateBackdrop(rect: rect, style: style, lightGlass: lightGlass, pill: false, embeddedShadow: true)
        return bounds.size
    }

    @discardableResult
    func drawCue(
        total: Double,
        remaining: Double,
        style: DesktopStyle,
        tight: Bool = false,
        backingScale: CGFloat? = nil
    ) -> CGSize {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        lastStyle = style
        alphaValue = style.opacity
        main.isHidden = true
        subtitle.isHidden = true
        cue.isHidden = false

        let hasGlass = style.backdrop != .none
        let lightGlass = style.backdrop == .adaptiveGlass && isLightAppearance
        let scale = backingScale ?? window?.backingScaleFactor ?? 2
        cue.configure(style: style, scale: scale, total: total, remaining: remaining, lightGlass: lightGlass)

        let padX: CGFloat = 16
        let padY: CGFloat = 9
        if tight {
            let outerMargin: CGFloat = hasGlass ? 0 : 4
            let boxPadX: CGFloat = hasGlass ? padX : 4
            let boxPadY: CGFloat = hasGlass ? padY : 4
            let targetSize = CGSize(
                width: ceil(cue.bounds.width + (boxPadX + outerMargin) * 2),
                height: ceil(cue.bounds.height + (boxPadY + outerMargin) * 2)
            )
            textHost.frame = CGRect(origin: .zero, size: targetSize)
            cue.position = CGPoint(x: targetSize.width / 2, y: targetSize.height / 2)
            updateBackdrop(
                rect: CGRect(origin: .zero, size: targetSize),
                style: style,
                lightGlass: lightGlass,
                pill: true,
                embeddedShadow: false
            )
            return targetSize
        }

        let edgeMargin: CGFloat = hasGlass ? 32 : 16
        let limit = max(40, (style.vertical ? bounds.height : bounds.width) - edgeMargin * 2)
        let size = style.vertical ? cue.bounds.height : cue.bounds.width
        let along = edgeMargin + size / 2 + (limit - size) * Double(style.align) / 2
        let center = style.vertical ? bounds.midX : bounds.midY
        cue.position = style.vertical ? CGPoint(x: center, y: bounds.height - along) : CGPoint(x: along, y: center)
        let inset = cue.frame.insetBy(dx: -padX, dy: -padY).integral
        let clamped = inset.intersection(bounds.insetBy(dx: 6, dy: 6))
        let rect = clamped.isNull ? inset : clamped
        updateBackdrop(rect: rect, style: style, lightGlass: lightGlass, pill: true, embeddedShadow: true)
        return bounds.size
    }

    private func updateBackdrop(
        rect: CGRect,
        style: DesktopStyle,
        lightGlass: Bool,
        pill: Bool,
        embeddedShadow: Bool
    ) {
        guard style.backdrop != .none, !rect.isEmpty else {
            backdropView.isHidden = true
            shadowLayer.isHidden = true
            return
        }

        let radius = pill ? min(rect.width, rect.height) / 2 : min(18, min(rect.width, rect.height) / 2)

        backdropView.isHidden = false
        backdropView.frame = rect
        backdropView.material = lightGlass ? .popover : .hudWindow
        backdropView.appearance = NSAppearance(named: lightGlass ? .aqua : .darkAqua)
        backdropView.layer?.cornerRadius = radius
        backdropView.layer?.borderColor =
            (lightGlass ? NSColor.black.withAlphaComponent(0.09) : NSColor.white.withAlphaComponent(0.16)).cgColor

        tintLayer.frame = backdropView.bounds
        tintLayer.cornerRadius = radius
        tintLayer.backgroundColor =
            (lightGlass
            ? NSColor(srgbRed: 0.98, green: 0.985, blue: 0.995, alpha: 0.50)
            : NSColor(srgbRed: 0.06, green: 0.08, blue: 0.11, alpha: 0.44)).cgColor

        if embeddedShadow {
            shadowLayer.isHidden = false
            shadowLayer.frame = rect
            shadowLayer.cornerRadius = radius
            shadowLayer.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
            shadowLayer.shadowColor = NSColor.black.cgColor
            shadowLayer.shadowOpacity = lightGlass ? 0.16 : 0.34
            shadowLayer.shadowRadius = 12
            shadowLayer.shadowOffset = CGSize(width: 0, height: -3)
            shadowLayer.shadowPath = CGPath(
                roundedRect: shadowLayer.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
        } else {
            shadowLayer.isHidden = true
        }
    }
}
