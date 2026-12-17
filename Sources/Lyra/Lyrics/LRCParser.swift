import Foundation

enum LRCParser {
    private static let clock = #"(\d{1,3}):([0-5]?\d)(?:[.:](\d{1,3}))?"#
    private static let row = try! NSRegularExpression(pattern: #"\["# + clock + #"\]"#)
    private static let marker = try! NSRegularExpression(pattern: "<" + clock + ">")

    private static func seconds(_ tag: NSTextCheckingResult, in text: NSString) -> Double {
        let minutes = Double(text.substring(with: tag.range(at: 1))) ?? 0
        let seconds = Double(text.substring(with: tag.range(at: 2))) ?? 0
        let fraction = tag.range(at: 3)
        guard fraction.location != NSNotFound else { return minutes * 60 + seconds }
        return minutes * 60 + seconds + (Double("0." + text.substring(with: fraction)) ?? 0)
    }

    static func parse(_ text: String, duration: TimeInterval) -> [Line] {
        var rows: [Double: [String]] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let string = String(raw)
            let ns = string as NSString
            let tags = row.matches(in: string, range: NSRange(location: 0, length: ns.length))
            guard let last = tags.last else { continue }
            let content = ns.substring(from: last.range.upperBound).trimmingCharacters(in: .whitespaces)
            for tag in tags {
                rows[seconds(tag, in: ns), default: []].append(content)
            }
        }
        let times = rows.keys.sorted()
        return times.enumerated().map { index, start in
            let end = index + 1 < times.count ? times[index + 1] : (duration > start ? duration : start + 6)
            let versions = (rows[start] ?? []).filter { !$0.isEmpty }
            let words = parseWords(versions.first ?? "", start: start, end: end)
            let original = words.map(\.text).joined()
            let translation = versions.dropFirst().lazy.map(plain).first {
                !$0.isEmpty && $0 != original && $0 != "//"
            }
            return Line(start: start, end: end, words: words, translation: translation)
        }
    }

    private static func plain(_ text: String) -> String {
        marker.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func parseWords(_ text: String, start: Double, end: Double) -> [Word] {
        let ns = text as NSString
        let tags = marker.matches(in: text, range: NSRange(location: 0, length: ns.length))
        let whole = [Word(start: start, end: end, text: plain(text))]
        var words: [Word] = []
        var offset = 0
        var cursor = start
        for tag in tags {
            let time = seconds(tag, in: ns)
            guard time >= cursor, time <= end else { return whole }
            if tag.range.location > offset {
                guard time > cursor else { return whole }
                let part = ns.substring(with: NSRange(location: offset, length: tag.range.location - offset))
                words.append(Word(start: cursor, end: time, text: part))
            }
            cursor = time
            offset = tag.range.upperBound
        }
        if offset < ns.length, cursor < end {
            words.append(Word(start: cursor, end: end, text: ns.substring(from: offset)))
        }
        guard words.count > 1, words.map(\.text).joined() == whole[0].text else { return whole }
        return words
    }
}
