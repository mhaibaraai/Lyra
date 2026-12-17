import CoreGraphics
import Foundation

struct WrappedSegment: Equatable {
    let text: String
    let words: [Word]
}

enum LyricWrap {
    private enum BreakKind {
        case punctuation
        case word
        case cjk
    }

    private struct BreakPoint {
        let index: Int
        let kind: BreakKind
    }

    private static let clausePunctuation: Set<Character> = [
        ",", ";", ":", "!", "?", ".",
        "，", "、", "；", "：", "！", "？", "。",
        "—", "–", "…", ")", "）", "」", "』", "”", "】", "》",
    ]

    private static let openingPunctuation: Set<Character> = [
        "(", "[", "{", "（", "「", "『", "“", "‘", "《", "【",
    ]

    private static let closingPunctuation: Set<Character> = [
        ",", ".", "!", "?", ";", ":", ")", "]", "}",
        "，", "。", "、", "！", "？", "；", "：", "）", "」", "』", "”", "’", "》", "】", "…", "·",
    ]

    /// Splits a line into visually balanced rows/columns while keeping words intact
    /// and preserving per-word timestamps across wrapped segments.
    static func wrap(
        _ line: Line,
        maxExtent: CGFloat,
        maxLines: Int = 3,
        measure: (String) -> CGFloat
    ) -> [WrappedSegment] {
        let chars = Array(line.text)
        guard !chars.isEmpty else { return [] }

        let limit = max(1, maxExtent)
        let allowedLines = max(1, maxLines)
        guard allowedLines > 1, measure(line.text) > limit else {
            return [WrappedSegment(text: line.text, words: line.words)]
        }

        // Bound pairwise measurements even when every character is a legal break.
        let candidates = candidateBreaks(in: chars)
        let budget = 40
        let breaks =
            candidates.count <= budget
            ? candidates
            : (0..<budget).map { i in
                let lo = i * candidates.count / budget
                let hi = (i + 1) * candidates.count / budget
                return candidates[lo..<hi].first(where: { $0.kind == .punctuation }) ?? candidates[(lo + hi) / 2]
            }
        var widthCache: [UInt64: CGFloat] = [:]

        func trimmedRange(_ start: Int, _ end: Int) -> (Int, Int) {
            var lo = start
            var hi = end
            while lo < hi && chars[lo].isWhitespace { lo += 1 }
            while hi > lo && chars[hi - 1].isWhitespace { hi -= 1 }
            return (lo, hi)
        }

        func extent(_ start: Int, _ end: Int) -> CGFloat {
            let (lo, hi) = trimmedRange(start, end)
            guard lo < hi else { return 0 }
            let key = (UInt64(lo) << 32) | UInt64(hi)
            if let cached = widthCache[key] { return cached }
            let value = measure(String(chars[lo..<hi]))
            widthCache[key] = value
            return value
        }

        if !breaks.isEmpty {
            let totalWidth = extent(0, chars.count)
            for count in 2...allowedLines {
                if let cuts = bestSplit(
                    count: count,
                    totalLength: chars.count,
                    totalWidth: totalWidth,
                    limit: limit,
                    breaks: breaks,
                    requireFit: true,
                    extent: extent
                ) {
                    return buildSegments(line: line, chars: chars, cuts: cuts, trimmedRange: trimmedRange)
                }
            }

            if let cuts = bestSplit(
                count: allowedLines,
                totalLength: chars.count,
                totalWidth: totalWidth,
                limit: limit,
                breaks: breaks,
                requireFit: false,
                extent: extent
            ) {
                return buildSegments(line: line, chars: chars, cuts: cuts, trimmedRange: trimmedRange)
            }
        }

        // Last-resort fallback when there are no natural breakpoints (e.g. a single long token).
        return [WrappedSegment(text: line.text, words: line.words)]
    }

    private static func bestSplit(
        count: Int,
        totalLength: Int,
        totalWidth: CGFloat,
        limit: CGFloat,
        breaks: [BreakPoint],
        requireFit: Bool,
        extent: (Int, Int) -> CGFloat
    ) -> [Int]? {
        let target = totalWidth / CGFloat(count)
        let norm = max(1, limit)

        if count == 2 {
            var bestScore = CGFloat.greatestFiniteMagnitude
            var bestCut: Int?
            for bp in breaks {
                let w1 = extent(0, bp.index)
                let w2 = extent(bp.index, totalLength)
                guard w1 > 0, w2 > 0 else { continue }
                if requireFit && (w1 > limit || w2 > limit) { continue }
                let overflow = requireFit ? 0 : max(0, max(w1, w2) - limit) / norm * 6
                let balance = pow((w1 - target) / norm, 2) + pow((w2 - target) / norm, 2)
                let score = overflow + balance + breakPenalty(bp.kind)
                if score < bestScore {
                    bestScore = score
                    bestCut = bp.index
                }
            }
            return bestCut.map { [$0] }
        }

        if count == 3 {
            let validFirst = breaks.filter { !requireFit || extent(0, $0.index) <= limit }
            let validSecond = breaks.filter { !requireFit || extent($0.index, totalLength) <= limit }
            var bestScore = CGFloat.greatestFiniteMagnitude
            var bestCuts: [Int]?
            for first in validFirst {
                let w1 = extent(0, first.index)
                guard w1 > 0 else { continue }
                for second in validSecond where second.index > first.index {
                    let w2 = extent(first.index, second.index)
                    let w3 = extent(second.index, totalLength)
                    guard w2 > 0, w3 > 0 else { continue }
                    if requireFit && w2 > limit { continue }
                    let overflow = requireFit ? 0 : max(0, max(w1, max(w2, w3)) - limit) / norm * 6
                    let balance =
                        pow((w1 - target) / norm, 2)
                        + pow((w2 - target) / norm, 2)
                        + pow((w3 - target) / norm, 2)
                    let score = overflow + balance + breakPenalty(first.kind) + breakPenalty(second.kind)
                    if score < bestScore {
                        bestScore = score
                        bestCuts = [first.index, second.index]
                    }
                }
            }
            return bestCuts
        }

        return nil
    }

    private static func breakPenalty(_ kind: BreakKind) -> CGFloat {
        switch kind {
        case .punctuation: return -0.18
        case .word: return 0
        case .cjk: return 0
        }
    }

    private static func candidateBreaks(in chars: [Character]) -> [BreakPoint] {
        guard chars.count > 1 else { return [] }
        var points: [BreakPoint] = []
        for i in 1..<chars.count {
            let prev = chars[i - 1]
            let curr = chars[i]
            if curr.isWhitespace { continue }

            if prev.isWhitespace {
                var j = i - 1
                while j > 0 && chars[j].isWhitespace { j -= 1 }
                let anchor = chars[j]
                if openingPunctuation.contains(anchor) { continue }
                let kind: BreakKind = clausePunctuation.contains(anchor) ? .punctuation : .word
                points.append(BreakPoint(index: i, kind: kind))
                continue
            }

            if openingPunctuation.contains(prev) || closingPunctuation.contains(curr) {
                continue
            }

            if clausePunctuation.contains(prev) {
                // Keep ASCII decimals/abbreviations like "3.14" or "U.S." together.
                if (prev == "." || prev == "," || prev == ":") && curr.isASCII && (curr.isLetter || curr.isNumber) {
                    continue
                }
                points.append(BreakPoint(index: i, kind: .punctuation))
                continue
            }

            if isCJK(prev) || isCJK(curr) {
                points.append(BreakPoint(index: i, kind: .cjk))
            }
        }
        return points
    }

    private static func isCJK(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF,  // Hiragana & Katakana
                0x3400...0x4DBF,  // CJK Extension A
                0x4E00...0x9FFF,  // CJK Unified Ideographs
                0xAC00...0xD7AF,  // Hangul Syllables
                0xF900...0xFAFF:  // CJK Compatibility Ideographs
                return true
            default:
                continue
            }
        }
        return false
    }

    private static func buildSegments(
        line: Line,
        chars: [Character],
        cuts: [Int],
        trimmedRange: (Int, Int) -> (Int, Int)
    ) -> [WrappedSegment] {
        let bounds = [0] + cuts + [chars.count]
        var segments: [WrappedSegment] = []
        for pairIndex in 0..<(bounds.count - 1) {
            let (lo, hi) = trimmedRange(bounds[pairIndex], bounds[pairIndex + 1])
            guard lo < hi else { continue }
            let text = String(chars[lo..<hi])
            let words = sliceWords(line.words, in: chars, range: lo..<hi)
            segments.append(WrappedSegment(text: text, words: words))
        }
        return segments.isEmpty ? [WrappedSegment(text: line.text, words: line.words)] : segments
    }

    private static func sliceWords(_ words: [Word], in chars: [Character], range: Range<Int>) -> [Word] {
        var result: [Word] = []
        var cursor = 0
        for word in words {
            let count = word.text.count
            let wStart = cursor
            let wEnd = cursor + count
            cursor = wEnd

            let oStart = max(wStart, range.lowerBound)
            let oEnd = min(wEnd, range.upperBound)
            guard oStart < oEnd else { continue }

            let slice = String(chars[oStart..<oEnd])
            if oStart == wStart && oEnd == wEnd {
                result.append(word)
                continue
            }

            let leadingOnlySpace = chars[wStart..<oStart].allSatisfy(\.isWhitespace)
            let trailingOnlySpace = chars[oEnd..<wEnd].allSatisfy(\.isWhitespace)
            let total = Double(max(1, count))
            let duration = word.end - word.start
            let start = leadingOnlySpace ? word.start : word.start + duration * Double(oStart - wStart) / total
            let end = trailingOnlySpace ? word.end : word.start + duration * Double(oEnd - wStart) / total
            result.append(Word(start: start, end: end, text: slice))
        }
        return result
    }
}
