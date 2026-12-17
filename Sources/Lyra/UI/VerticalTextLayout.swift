import AppKit
import CoreText
import QuartzCore

/// Exact top-to-bottom vertical typesetting layout for CJK / Hangul / mixed-Latin lyrics.
/// Uses a single CoreText coordinate space for both measurement and drawing so glyphs never clip.
struct VerticalTextLayout {
    enum Kind {
        case space
        case upright(String)
        case rotatedInline(String)
    }

    struct Atom {
        let kind: Kind
        let charRange: Range<Int>
        let yStart: CGFloat
        let yEnd: CGFloat
    }

    static let topPad: CGFloat = 3
    static let bottomPad: CGFloat = 3

    let atoms: [Atom]
    let totalChars: Int
    let size: CGSize

    private static let verticalPunctuation: [Character: String] = [
        "(": "︵", "（": "︵",
        ")": "︶", "）": "︶",
        "[": "﹇", "［": "﹇",
        "]": "﹈", "］": "﹈",
        "【": "︻", "】": "︼",
        "「": "﹁", "」": "﹂",
        "『": "﹃", "』": "﹄",
        "《": "︽", "》": "︾",
        "〈": "︿", "〉": "﹀",
        "—": "︱", "–": "︱",
        "…": "⋮",
    ]

    static func build(_ text: String, font: NSFont) -> VerticalTextLayout {
        let chars = Array(text)
        guard !chars.isEmpty else {
            return VerticalTextLayout(atoms: [], totalChars: 0, size: .zero)
        }

        let pt = font.pointSize
        let uprightStep = ceil(pt * 1.12)
        let spaceStep = max(4, round(pt * 0.42))
        let lineAttrs: [NSAttributedString.Key: Any] = [.font: font]

        var atoms: [Atom] = []
        var cursorY = topPad
        var maxColumnWidth = ceil(pt * 1.04)
        var i = 0

        while i < chars.count {
            // 1. Collapse consecutive whitespace into a compact vertical breath pause.
            if chars[i].isWhitespace {
                let start = i
                while i < chars.count && chars[i].isWhitespace { i += 1 }
                let nextY = cursorY + spaceStep
                atoms.append(Atom(kind: .space, charRange: start..<i, yStart: cursorY, yEnd: nextY))
                cursorY = nextY
                continue
            }

            // 2. Parenthesized pure-Latin run such as "(ROSÉ)" or "[Yeah]" -> single inline 90° run.
            if let end = matchParenthesizedLatin(chars, from: i) {
                let run = String(chars[i..<end])
                    .replacingOccurrences(of: "（", with: "(")
                    .replacingOccurrences(of: "）", with: ")")
                let (w, h) = measureRun(run, attrs: lineAttrs)
                let advance = ceil(w) + 2
                maxColumnWidth = max(maxColumnWidth, ceil(h))
                atoms.append(
                    Atom(kind: .rotatedInline(run), charRange: i..<end, yStart: cursorY, yEnd: cursorY + advance))
                cursorY += advance
                i = end
                continue
            }

            // 3. Contiguous Latin / digit word of length >= 2 (e.g. "FIRE", "ROSÉ", "don't") -> inline 90° run.
            if let end = matchLatinWord(chars, from: i) {
                let run = String(chars[i..<end])
                let (w, h) = measureRun(run, attrs: lineAttrs)
                let advance = ceil(w) + 2
                maxColumnWidth = max(maxColumnWidth, ceil(h))
                atoms.append(
                    Atom(kind: .rotatedInline(run), charRange: i..<end, yStart: cursorY, yEnd: cursorY + advance))
                cursorY += advance
                i = end
                continue
            }

            // 4. Single upright CJK / Hangul / Kana / vertical punctuation glyph.
            let ch = chars[i]
            let mapped = verticalPunctuation[ch] ?? String(ch)
            let (w, _) = measureRun(mapped, attrs: lineAttrs)
            maxColumnWidth = max(maxColumnWidth, ceil(w))
            let step = verticalPunctuation[ch] != nil ? ceil(pt * 1.04) : uprightStep
            atoms.append(Atom(kind: .upright(mapped), charRange: i..<(i + 1), yStart: cursorY, yEnd: cursorY + step))
            cursorY += step
            i += 1
        }

        let totalWidth = ceil(maxColumnWidth) + 2
        let totalHeight = ceil(cursorY + bottomPad)
        return VerticalTextLayout(
            atoms: atoms,
            totalChars: chars.count,
            size: CGSize(width: totalWidth, height: totalHeight)
        )
    }

    /// Returns exact top-down Y offset (0...size.height) for a character index in `0...totalChars`.
    func yOffset(forCharIndex index: Int) -> CGFloat {
        guard !atoms.isEmpty else { return 0 }
        if index <= 0 { return atoms.first?.yStart ?? 0 }
        if index >= totalChars { return size.height }

        for atom in atoms {
            if index <= atom.charRange.lowerBound {
                return atom.yStart
            }
            if index < atom.charRange.upperBound {
                let span = max(1, atom.charRange.count)
                let fraction = CGFloat(index - atom.charRange.lowerBound) / CGFloat(span)
                return atom.yStart + (atom.yEnd - atom.yStart) * fraction
            }
        }
        return size.height
    }

    private static func measureRun(_ text: String, attrs: [NSAttributedString.Key: Any]) -> (
        width: CGFloat, height: CGFloat
    ) {
        let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, nil))
        return (width, ascent + descent)
    }

    private static func matchParenthesizedLatin(_ chars: [Character], from start: Int) -> Int? {
        let open = chars[start]
        let close: Character
        switch open {
        case "(": close = ")"
        case "（": close = "）"
        case "[": close = "]"
        default: return nil
        }
        var j = start + 1
        var hasLatin = false
        while j < chars.count && chars[j] != close {
            let c = chars[j]
            if isLatinOrDigit(c) {
                hasLatin = true
            } else if c != " " && c != "'" && c != "’" && c != "-" && c != "." && c != "&" && c != "!" && c != "?" {
                return nil
            }
            j += 1
        }
        guard hasLatin, j < chars.count, chars[j] == close, j - start <= 24 else { return nil }
        return j + 1
    }

    private static func matchLatinWord(_ chars: [Character], from start: Int) -> Int? {
        guard isLatinOrDigit(chars[start]) else { return nil }
        var j = start + 1
        while j < chars.count {
            let c = chars[j]
            if isLatinOrDigit(c) {
                j += 1
            } else if (c == "'" || c == "’" || c == "-" || c == ".") && j + 1 < chars.count
                && isLatinOrDigit(chars[j + 1])
            {
                j += 1
            } else {
                break
            }
        }
        return (j - start >= 2) ? j : nil
    }

    private static func isLatinOrDigit(_ c: Character) -> Bool {
        guard let scalar = c.unicodeScalars.first else { return false }
        let v = scalar.value
        return (0x0041...0x005A).contains(v)
            || (0x0061...0x007A).contains(v)
            || (0x0030...0x0039).contains(v)
            || (0x00C0...0x024F).contains(v)
    }
}

/// CoreText-backed Retina layer for upright vertical text columns.
/// Renders each glyph/rotated Latin run directly at `VerticalTextLayout` coordinates with zero clipping.
final class VerticalGlyphLayer: CALayer {
    private var verticalLayout: VerticalTextLayout?
    private var font: NSFont = .systemFont(ofSize: 18)
    private var textColor: NSColor = .white

    override init() {
        super.init()
        isOpaque = false
        masksToBounds = false
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func update(layout: VerticalTextLayout, font: NSFont, color: NSColor, scale: CGFloat) {
        self.verticalLayout = layout
        self.font = font
        self.textColor = color
        self.contentsScale = scale
        setNeedsDisplay()
    }

    override func draw(in ctx: CGContext) {
        guard let verticalLayout else { return }
        ctx.saveGState()
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(false)
        ctx.setAllowsFontSubpixelPositioning(true)
        ctx.setShouldSubpixelPositionFonts(true)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
        ]
        let height = bounds.height
        let midX = bounds.width / 2

        for atom in verticalLayout.atoms {
            let slotMidY = height - (atom.yStart + atom.yEnd) / 2
            switch atom.kind {
            case .space:
                continue
            case .upright(let glyph):
                let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: glyph, attributes: attrs))
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, nil))
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: midX - width / 2, y: slotMidY - (ascent - descent) / 2)
                CTLineDraw(ctLine, ctx)
            case .rotatedInline(let run):
                let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: run, attributes: attrs))
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, nil))
                ctx.saveGState()
                ctx.translateBy(x: midX, y: slotMidY)
                ctx.rotate(by: -.pi / 2)
                ctx.textMatrix = .identity
                ctx.textPosition = CGPoint(x: -width / 2, y: -(ascent - descent) / 2)
                CTLineDraw(ctLine, ctx)
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()
    }
}
