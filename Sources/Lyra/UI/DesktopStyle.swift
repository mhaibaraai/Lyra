import AppKit
import SwiftUI

struct Ink: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(_ white: Double = 1, _ opacity: Double = 1) {
        red = white
        green = white
        blue = white
        alpha = opacity
    }

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(hex: UInt32, alpha: Double = 1) {
        self.red = Double((hex >> 16) & 0xFF) / 255
        self.green = Double((hex >> 8) & 0xFF) / 255
        self.blue = Double(hex & 0xFF) / 255
        self.alpha = alpha
    }

    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    var native: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    var color: Color {
        get { Color(nsColor: native) }
        set {
            guard let rgb = NSColor(newValue).usingColorSpace(.sRGB) else { return }
            red = rgb.redComponent
            green = rgb.greenComponent
            blue = rgb.blueComponent
            alpha = rgb.alphaComponent
        }
    }

    func approximatelyEquals(_ other: Ink, tolerance: Double = 0.01) -> Bool {
        abs(red - other.red) <= tolerance
            && abs(green - other.green) <= tolerance
            && abs(blue - other.blue) <= tolerance
            && abs(alpha - other.alpha) <= tolerance
    }
}

struct LyricPalette: Identifiable, Equatable, Sendable {
    let id: String
    let sung: Ink
    let pending: Ink
    let secondary: Ink

    var name: String {
        L10n.string("palette.\(id)")
    }

    /// Curated desktop lyric color palettes designed for dark frosted glass and optical bare text.
    static let all: [LyricPalette] = [
        LyricPalette(
            id: "frost-white",
            sung: Ink(hex: 0xFFFFFF),
            pending: Ink(hex: 0xCBD5E1, alpha: 0.56),
            secondary: Ink(hex: 0xE2E8F0, alpha: 0.82)
        ),
        LyricPalette(
            id: "emerald-green",
            sung: Ink(hex: 0x34D399),
            pending: Ink(hex: 0xF1F5F9, alpha: 0.58),
            secondary: Ink(hex: 0xE2E8F0, alpha: 0.82)
        ),
        LyricPalette(
            id: "sky-blue",
            sung: Ink(hex: 0x38BDF8),
            pending: Ink(hex: 0xF1F5F9, alpha: 0.58),
            secondary: Ink(hex: 0xBAE6FD, alpha: 0.84)
        ),
        LyricPalette(
            id: "amber-glow",
            sung: Ink(hex: 0xFBBF24),
            pending: Ink(hex: 0xF5F5F4, alpha: 0.58),
            secondary: Ink(hex: 0xFEF3C7, alpha: 0.84)
        ),
        LyricPalette(
            id: "rose-bloom",
            sung: Ink(hex: 0xFB7185),
            pending: Ink(hex: 0xF4F4F5, alpha: 0.58),
            secondary: Ink(hex: 0xFECDD3, alpha: 0.84)
        ),
        LyricPalette(
            id: "violet-mist",
            sung: Ink(hex: 0xA78BFA),
            pending: Ink(hex: 0xF4F4F5, alpha: 0.58),
            secondary: Ink(hex: 0xDDD6FE, alpha: 0.84)
        ),
    ]

    static let `default` = all[0]
}

struct DesktopStyle: Codable, Equatable, Sendable {
    // Raw values remain in Simplified Chinese for backward-compatible UserDefaults JSON decoding.
    enum Rows: String, Codable, CaseIterable, Sendable {
        case auto = "自动"
        case single = "单行"
        case next = "下一句"
        case translation = "译文"

        var localizedTitle: String {
            switch self {
            case .auto: return L10n.string("appearance.rows.auto")
            case .single: return L10n.string("appearance.rows.single")
            case .next: return L10n.string("appearance.rows.next")
            case .translation: return L10n.string("appearance.rows.translation")
            }
        }
    }
    enum Script: String, Codable, CaseIterable, Sendable {
        case simplified = "简体"
        case traditional = "繁体"
        case original = "原文"

        var localizedTitle: String {
            switch self {
            case .simplified: return L10n.string("appearance.script.simplified")
            case .traditional: return L10n.string("appearance.script.traditional")
            case .original: return L10n.string("appearance.script.original")
            }
        }
    }
    enum Backdrop: String, Codable, CaseIterable, Sendable {
        case darkGlass = "深色胶囊"
        case adaptiveGlass = "跟随外观"
        case none = "无底框"

        var localizedTitle: String {
            switch self {
            case .darkGlass: return L10n.string("appearance.backdrop.darkGlass")
            case .adaptiveGlass: return L10n.string("appearance.backdrop.adaptiveGlass")
            case .none: return L10n.string("appearance.backdrop.none")
            }
        }
    }
    enum TextShadow: String, Codable, CaseIterable, Sendable {
        case none = "无"
        case soft = "柔和"
        case crisp = "清晰"

        var localizedTitle: String {
            switch self {
            case .none: return L10n.string("appearance.shadow.none")
            case .soft: return L10n.string("appearance.shadow.soft")
            case .crisp: return L10n.string("appearance.shadow.crisp")
            }
        }
    }
    enum HoverAction: String, Codable, CaseIterable, Sendable {
        case fade = "淡出避让"
        case controls = "显示控制条"
        case none = "无操作"

        var localizedTitle: String {
            switch self {
            case .fade: return L10n.string("general.hover.fade")
            case .controls: return L10n.string("general.hover.controls")
            case .none: return L10n.string("general.hover.none")
            }
        }
    }

    var rows = Rows.auto
    var script = Script.simplified
    // Optional backing fields keep legacy UserDefaults JSON backward-compatible.
    private var backdropPreference: Backdrop?
    private var textShadowPreference: TextShadow?
    private var spacingPreference: Double?
    private var maxSpanPreference: Double?
    private var hoverPreference: Bool?
    private var hoverActionPreference: HoverAction?
    private var capturePreference: Bool?
    private var menuBarIconPreference: Bool?

    var backdrop: Backdrop {
        get { backdropPreference ?? .darkGlass }
        set { backdropPreference = newValue }
    }
    var textShadow: TextShadow {
        get { textShadowPreference ?? .soft }
        set { textShadowPreference = newValue }
    }
    var spacing: Double {
        get { spacingPreference ?? 0.0 }
        set { spacingPreference = newValue }
    }
    var maxSpanRatio: Double {
        get { min(max(maxSpanPreference ?? 0.72, 0.30), 0.90) }
        set { maxSpanPreference = min(max(newValue, 0.30), 0.90) }
    }
    var hoverAction: HoverAction {
        get {
            if !showMenuBarIcon { return .controls }
            if let hoverActionPreference { return hoverActionPreference }
            if let hoverPreference { return hoverPreference ? .fade : .none }
            return .controls
        }
        set {
            let resolved: HoverAction = !showMenuBarIcon ? .controls : newValue
            hoverActionPreference = resolved
            hoverPreference = (resolved == .fade)
        }
    }
    var fadeOnHover: Bool {
        get { hoverAction == .fade }
        set { hoverAction = newValue ? .fade : .none }
    }
    var hideOnCapture: Bool {
        get { capturePreference ?? true }
        set { capturePreference = newValue }
    }
    var showMenuBarIcon: Bool {
        get { menuBarIconPreference ?? true }
        set {
            menuBarIconPreference = newValue
            if !newValue && hoverAction != .controls {
                hoverAction = .controls
            }
        }
    }

    var locked = true
    var vertical = false
    var hideFullScreen = true
    var announce = true
    var karaoke = true
    var fontName = ""
    var size = 18.0
    var weight = 6
    var align = 1
    var opacity = 1.0
    var sung = LyricPalette.default.sung
    var pending = LyricPalette.default.pending
    var subtitle = LyricPalette.default.secondary

    var lineSpacing: Double { spacing }

    var matchedPaletteID: String? {
        LyricPalette.all.first {
            sung.approximatelyEquals($0.sung)
                && pending.approximatelyEquals($0.pending)
                && subtitle.approximatelyEquals($0.secondary)
        }?.id
    }

    var matchedPaletteName: String {
        LyricPalette.all.first { $0.id == matchedPaletteID }?.name ?? L10n.string("palette.custom")
    }

    var isDefaultAppearance: Bool {
        let base = DesktopStyle()
        return rows == base.rows
            && script == base.script
            && backdrop == base.backdrop
            && textShadow == base.textShadow
            && vertical == base.vertical
            && fontName == base.fontName
            && size == base.size
            && spacing == base.spacing
            && abs(maxSpanRatio - base.maxSpanRatio) < 0.001
            && weight == base.weight
            && align == base.align
            && opacity == base.opacity
            && sung == base.sung
            && pending == base.pending
            && subtitle == base.subtitle
    }

    var isDefaultGeneral: Bool {
        let base = DesktopStyle()
        return karaoke == base.karaoke
            && announce == base.announce
            && hideFullScreen == base.hideFullScreen
            && hideOnCapture == base.hideOnCapture
            && showMenuBarIcon == base.showMenuBarIcon
            && hoverAction == base.hoverAction
            && locked == base.locked
    }

    mutating func resetGeneral() {
        let base = DesktopStyle()
        karaoke = base.karaoke
        announce = base.announce
        hideFullScreen = base.hideFullScreen
        hideOnCapture = base.hideOnCapture
        showMenuBarIcon = base.showMenuBarIcon
        hoverAction = base.hoverAction
        locked = base.locked
    }

    mutating func resetAppearance() {
        let base = DesktopStyle()
        rows = base.rows
        script = base.script
        backdrop = base.backdrop
        textShadow = base.textShadow
        vertical = base.vertical
        fontName = base.fontName
        size = base.size
        spacing = base.spacing
        maxSpanRatio = base.maxSpanRatio
        weight = base.weight
        align = base.align
        opacity = base.opacity
        sung = base.sung
        pending = base.pending
        subtitle = base.subtitle
    }

    mutating func apply(_ palette: LyricPalette) {
        sung = palette.sung
        pending = palette.pending
        subtitle = palette.secondary
    }

    func applyTextShadow(to layer: CALayer, lightGlass: Bool, pointSize: CGFloat) {
        if backdrop == .none {
            switch textShadow {
            case .none:
                layer.shadowOpacity = 0
                layer.shadowRadius = 0
                layer.shadowOffset = .zero
            case .soft:
                layer.shadowColor = NSColor.black.cgColor
                layer.shadowOpacity = 0.42
                layer.shadowRadius = max(1.0, min(2.0, pointSize * 0.06))
                layer.shadowOffset = CGSize(width: 0, height: -0.5)
            case .crisp:
                layer.shadowColor = NSColor.black.cgColor
                layer.shadowOpacity = 0.72
                layer.shadowRadius = max(1.5, min(3.0, pointSize * 0.10))
                layer.shadowOffset = CGSize(width: 0, height: -1)
            }
        } else if lightGlass {
            layer.shadowOpacity = 0
            layer.shadowRadius = 0
            layer.shadowOffset = .zero
        } else {
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.30
            layer.shadowRadius = max(1.2, min(2.4, pointSize * 0.08))
            layer.shadowOffset = CGSize(width: 0, height: -1)
        }
    }

    func resolvedInks(lightGlass: Bool) -> (sung: Ink, pending: Ink, subtitle: Ink) {
        guard lightGlass else { return (sung, pending, subtitle) }
        if sung.luminance > 0.85 {
            return (
                Ink(hex: 0x0F172A, alpha: 0.96),
                Ink(hex: 0x475569, alpha: 0.46),
                Ink(hex: 0x334155, alpha: 0.78)
            )
        }
        return (
            Ink(red: sung.red * 0.68, green: sung.green * 0.68, blue: sung.blue * 0.68, alpha: 0.98),
            Ink(hex: 0x475569, alpha: 0.48),
            Ink(hex: 0x334155, alpha: 0.78)
        )
    }

    func hidden(fullScreen: Bool, capturing: Bool) -> Bool {
        (capturing && hideOnCapture) || (fullScreen && hideFullScreen)
    }

    func secondary(_ line: Line, _ next: Line?) -> String? {
        switch rows {
        case .auto: return line.cleanTranslation ?? next?.text
        case .single: return nil
        case .translation: return line.cleanTranslation
        case .next: return next?.text
        }
    }

    func convert(_ text: String) -> String {
        guard script != .original, !TrackMatch.containsKana(text) else { return text }
        let transform = StringTransform(script == .simplified ? "Traditional-Simplified" : "Simplified-Traditional")
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    func formatted(_ line: Line) -> Line {
        guard script != .original, !TrackMatch.containsKana(line.text) else { return line }
        var copy = line
        let chars = Array(convert(line.text))
        var cursor = 0
        for i in copy.words.indices {
            let text = copy.words[i].text
            copy.words[i].text =
                chars.count == line.text.count
                ? String(chars[cursor..<(cursor + text.count)]) : convert(text)
            cursor += text.count
        }
        return copy
    }

    func font(_ pointSize: Double) -> NSFont {
        if !fontName.isEmpty,
            let font = NSFontManager.shared.font(withFamily: fontName, traits: [], weight: weight, size: pointSize)
        {
            return font
        }
        return NSFont.systemFont(ofSize: pointSize, weight: weight >= 8 ? .bold : weight >= 6 ? .semibold : .regular)
    }

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "desktopStyle"),
            let value = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return value
    }
}
