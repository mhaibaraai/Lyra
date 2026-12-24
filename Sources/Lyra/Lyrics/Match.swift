import Foundation

extension TrackInfo {
    /// Preserved exact alphanumeric normalization used by `cacheKey` and `sameRecording`.
    static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    func score(title: String, artists: [String], album: String, duration seconds: Double) -> Double? {
        TrackMatch.metadataScore(
            track: self,
            candidateTitle: title,
            candidateArtists: artists,
            candidateAlbum: album,
            candidateDuration: seconds
        )
    }
}

enum TrackMatch {
    /// Task-local flag enabled only during manual lyric search so automatic playback matching stays strict.
    @TaskLocal static var relaxedSearch = false

    /// Hard duration cutoff (seconds) for candidate filtering; wider than the old 4s cliff
    /// to tolerate intro/outro differences while rejecting distinct live/extended cuts.
    static let maxDurationDifference: Double = 10.0

    private static let trailingDecorationRegex = try! NSRegularExpression(
        pattern:
            #"(?i)\s*[-–—]\s*(?:single|ep|deluxe(?:\s+edition)?|remaster(?:ed)?(?:\s+\d{4})?|\d{4}\s+remaster(?:ed)?|explicit|clean|bonus\s+track|original\s+(?:motion\s+picture\s+)?soundtrack|电影《[^》]+》.*|电视剧《[^》]+》.*|网剧《[^》]+》.*|动漫《[^》]+》.*|游戏《[^》]+》.*)$"#
    )
    private static let bracketDecorationRegex = try! NSRegularExpression(
        pattern:
            #"(?i)\s*[(（\[【]\s*(?:(?:feat\.?|ft\.?|featuring|with|prod\.?)\s+[^)）\]】]+|remaster(?:ed)?(?:\s+\d{4})?|\d{4}\s+remaster(?:ed)?|deluxe(?:\s+edition)?|single(?:\s+version)?|album\s+version|original\s+version|radio\s+edit|explicit|clean|bonus\s+track|audio|official\s+.*|电影《[^》]+》.*|电视剧《[^》]+》.*|主题曲|插曲|片尾曲|片头曲)\s*[)）\]】]"#
    )
    private static let trailingFeatRegex = try! NSRegularExpression(
        pattern: #"(?i)\s+(?:feat\.?|ft\.?|featuring)\s+.+$"#
    )
    private static let trailingParentheticalRegex = try! NSRegularExpression(
        pattern: #"\s*[(（\[【]([^()（）\[\]【】]+)[)）\]】]\s*$"#
    )
    private static let trailingVersionDashRegex = try! NSRegularExpression(
        pattern:
            #"(?i)\s+[-–—]\s*(?:apple\s+music\s+live|live\b.*|concert\b.*|acoustic\b.*|unplugged\b.*|remix\b.*|.*?\b(?:version|ver\.?|mix|edit)\b.*|现场.*|演唱会.*|不插电.*|伴奏.*|纯音乐.*)$"#
    )
    private static let artistSplitRegex = try! NSRegularExpression(
        pattern: #"(?i)\s*(?:,|、|&|＆|/|;|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b|×|\s+x\s+)\s*"#
    )
    private static let smartQuoteMap: [Character: Character] = [
        "’": "'", "‘": "'", "′": "'", "ʼ": "'", "`": "'",
        "“": "\"", "”": "\"", "－": "-", "–": "-", "—": "-",
    ]

    static func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x3040...0x309F).contains(s.value) || (0x30A0...0x30FF).contains(s.value)
        }
    }

    static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0xAC00...0xD7AF).contains(s.value) || (0x1100...0x11FF).contains(s.value)
                || (0x3130...0x318F).contains(s.value)
        }
    }

    static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value)
        }
    }

    /// Converts Traditional Chinese to Simplified only when no Japanese Kana is present,
    /// avoiding corrupting Japanese kanji titles into Chinese simplifications.
    static func toSimplifiedPreservingJapanese(_ text: String) -> String {
        guard containsHan(text), !containsKana(text) else { return text }
        let transform = StringTransform("Traditional-Simplified")
        return text.applyingTransform(transform, reverse: false) ?? text
    }

    static func foldQuotes(_ text: String) -> String {
        String(text.map { smartQuoteMap[$0] ?? $0 })
    }

    static func canonical(_ value: String) -> String {
        let folded = toSimplifiedPreservingJapanese(foldQuotes(value))
            .folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive], locale: nil)
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// Strips promo/edition decorations (feat, remastered, single, soundtrack tails)
    /// while preserving recording version markers (live, remix, acoustic, japanese ver, etc.).
    static func stripDecorations(_ title: String) -> String {
        var s = foldQuotes(title).trimmingCharacters(in: .whitespacesAndNewlines)
        for regex in [bracketDecorationRegex, trailingDecorationRegex, trailingFeatRegex] {
            let range = NSRange(s.startIndex..., in: s)
            let stripped = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty { s = stripped }
        }
        return collapseSpaces(s)
    }

    /// Strips non-version parenthetical subtitles such as "Ego (自尊)" -> "Ego"
    /// or "BIGBANG (빅뱅)" -> "BIGBANG", while keeping version markers intact.
    static func coreTitle(_ title: String) -> String {
        var s = stripDecorations(title)
        for _ in 0..<2 {
            let ns = s as NSString
            guard
                let match = trailingParentheticalRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length))
            else { break }
            let inner = ns.substring(with: match.range(at: 1))
            if !versionTags(title: inner, album: "").isEmpty { break }
            let prefix = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.isEmpty { break }
            s = prefix
        }
        return collapseSpaces(s)
    }

    /// Strips trailing parentheticals (including version markers) and dashed version tails
    /// so manual fallback search can locate studio or alternate live editions.
    static func baseTitle(_ title: String) -> String {
        var s = stripDecorations(title)
        for _ in 0..<2 {
            let ns = s as NSString
            guard
                let match = trailingParentheticalRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length))
            else { break }
            let prefix = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.isEmpty { break }
            s = prefix
        }
        let range = NSRange(s.startIndex..., in: s)
        let stripped = trailingVersionDashRegex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !stripped.isEmpty { s = stripped }
        return collapseSpaces(s)
    }

    /// Extracts meaningful recording and language-edition version tags from title and album.
    static func versionTags(title: String, album: String) -> Set<String> {
        let combined = toSimplifiedPreservingJapanese(foldQuotes("\(title) \(album)")).lowercased()
        var tags: Set<String> = []

        func has(_ pattern: String) -> Bool {
            combined.range(of: pattern, options: .regularExpression) != nil
        }

        if has(#"(?:^|[\s\-(\[（【])(live|concert|现场|演唱会)(?:$|[\s\-)\]）】])"#) { tags.insert("live") }
        if has(#"(?:^|[\s\-(\[（【])(remix|mix|混音)(?:$|[\s\-)\]）】])"#) { tags.insert("remix") }
        if has(#"(?:^|[\s\-(\[（【])(acoustic|unplugged|不插电|木吉他)(?:$|[\s\-)\]）】])"#) { tags.insert("acoustic") }
        if has(#"(?:^|[\s\-(\[（【])(instrumental|off\s+vocal|karaoke|伴奏|纯音乐|无人声|inst\.?)(?:$|[\s\-)\]）】])"#) {
            tags.insert("instrumental")
        }
        if has(#"(?:^|[\s\-(\[（【])(dj版?|club\s+mix)(?:$|[\s\-)\]）】])"#) { tags.insert("dj") }
        if has(#"(?:^|[\s\-(\[（【])(cover|翻唱)(?:$|[\s\-)\]）】])"#) { tags.insert("cover") }
        if has(#"(?:^|[\s\-(\[（【])(sped\s*up|nightcore|slowed|reverb)(?:$|[\s\-)\]）】])"#) { tags.insert("tempo") }
        if has(#"taylor'?s\s+version|re-?record"#) { tags.insert("rerecord") }

        if album.range(of: #"(?i)\bremaster(?:ed)?\b|重制版"#, options: .regularExpression) != nil {
            tags.insert("remaster")
        }
        // Explicit language-edition markers distinguish e.g. "EGO (Japanese Version)" from Korean original.
        if has(#"(?:japanese|jpn|jp)\s*(?:ver\.?|version|edition)|日文版|日语版|日本語(?:版|ver)"#) {
            tags.insert("lang:ja")
        }
        if has(#"(?:korean|kor|kr)\s*(?:ver\.?|version|edition)|韩文版|韩语版|한국어"#) {
            tags.insert("lang:ko")
        }
        if has(#"(?:chinese|chn|mandarin|cantonese)\s*(?:ver\.?|version|edition)|中文版|国语版|粤语版"#) {
            tags.insert("lang:zh")
        }
        if has(#"(?:english|eng)\s*(?:ver\.?|version|edition)|英文版|英语版"#) {
            tags.insert("lang:en")
        }
        return tags
    }

    static func versionMismatch(trackTitle: String, trackAlbum: String, candidateTitle: String, candidateAlbum: String)
        -> Bool
    {
        let a = versionTags(title: trackTitle, album: trackAlbum)
        let b = versionTags(title: candidateTitle, album: candidateAlbum)
        if a == b { return false }
        // Allow album-only "live" vs title-only "live" to match (handled since both enter `a` / `b`),
        // but reject mismatches on recording or explicit language editions.
        return true
    }

    /// Expands multi-artist strings and bilingual aliases like "BIGBANG (빅뱅)" or "周杰伦 (Jay Chou)".
    static func splitArtists(_ raw: String) -> [String] {
        let folded = foldQuotes(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folded.isEmpty else { return [] }
        var pieces: [String] = [folded]
        let ns = folded as NSString
        let matches = artistSplitRegex.matches(in: folded, range: NSRange(location: 0, length: ns.length))
        var cursor = 0
        for match in matches {
            let seg = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            if !seg.isEmpty { pieces.append(seg) }
            cursor = match.range.upperBound
        }
        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            if !tail.isEmpty { pieces.append(tail) }
        }
        var expanded: [String] = []
        var seen: Set<String> = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            for variant in artistParentheticalVariants(trimmed) {
                let key = canonical(variant)
                if !key.isEmpty && seen.insert(key).inserted {
                    expanded.append(variant)
                }
            }
        }
        return expanded
    }

    private static func artistParentheticalVariants(_ text: String) -> [String] {
        var out = [text]
        let ns = text as NSString
        if let match = trailingParentheticalRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            let outside = ns.substring(to: match.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let inside = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !outside.isEmpty { out.append(outside) }
            if !inside.isEmpty { out.append(inside) }
        }
        return out
    }

    static func titleSimilarity(
        _ trackTitle: String,
        _ candidateTitle: String,
        relaxed: Bool = TrackMatch.relaxedSearch
    ) -> Double {
        let aFull = canonical(trackTitle)
        let bFull = canonical(candidateTitle)
        guard !aFull.isEmpty, !bFull.isEmpty else { return 0 }
        if aFull == bFull { return 1.0 }

        let aDec = canonical(stripDecorations(trackTitle))
        let bDec = canonical(stripDecorations(candidateTitle))
        if !aDec.isEmpty, aDec == bDec { return 0.96 }

        let aCore = canonical(coreTitle(trackTitle))
        let bCore = canonical(coreTitle(candidateTitle))
        if !aCore.isEmpty, aCore == bCore { return 0.92 }

        let aFallback: String
        let bFallback: String
        if relaxed {
            let aBase = canonical(baseTitle(trackTitle))
            let bBase = canonical(baseTitle(candidateTitle))
            if !aBase.isEmpty, aBase == bBase { return 0.88 }
            aFallback = (!aBase.isEmpty && !bBase.isEmpty) ? aBase : aCore
            bFallback = (!aBase.isEmpty && !bBase.isEmpty) ? bBase : bCore
        } else {
            aFallback = aCore
            bFallback = bCore
        }

        // Handle bilingual titles joined by space/slash or one side having subtitle.
        if !aFallback.isEmpty, !bFallback.isEmpty {
            let shorter = aFallback.count <= bFallback.count ? aFallback : bFallback
            let longer = aFallback.count <= bFallback.count ? bFallback : aFallback
            let minLen = containsHan(shorter) || containsHangul(shorter) || containsKana(shorter) ? 2 : 3
            if shorter.count >= minLen, longer.contains(shorter), Double(shorter.count) / Double(longer.count) >= 0.42 {
                return 0.85
            }
            return levenshteinSimilarity(aFallback, bFallback)
        }
        return levenshteinSimilarity(aFull, bFull)
    }

    static func artistSimilarity(_ trackArtist: String, _ candidateArtists: [String]) -> Double {
        let trackTokens = splitArtists(trackArtist).map(canonical).filter { !$0.isEmpty }
        let candTokens = candidateArtists.flatMap(splitArtists).map(canonical).filter { !$0.isEmpty }
        guard !trackTokens.isEmpty, !candTokens.isEmpty else { return 0 }

        if canonical(trackArtist) == canonical(candidateArtists.joined(separator: " ")) { return 1.0 }

        let candSet = Set(candTokens)
        let exactMatches = trackTokens.filter { candSet.contains($0) }
        if !exactMatches.isEmpty {
            return exactMatches.count == trackTokens.count ? 1.0 : 0.92
        }

        var best = 0.0
        for a in trackTokens {
            for b in candTokens {
                let shorter = a.count <= b.count ? a : b
                let longer = a.count <= b.count ? b : a
                let minLen = containsHan(shorter) || containsHangul(shorter) || containsKana(shorter) ? 2 : 3
                if shorter.count >= minLen, longer.contains(shorter) {
                    best = max(best, 0.86)
                } else {
                    best = max(best, levenshteinSimilarity(a, b))
                }
            }
        }
        return best
    }

    static func albumSimilarity(_ trackAlbum: String, _ candidateAlbum: String) -> Double {
        let a = canonical(trackAlbum)
        let b = canonical(candidateAlbum)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b { return 1.0 }

        let aCore = canonical(coreTitle(trackAlbum))
        let bCore = canonical(coreTitle(candidateAlbum))
        if !aCore.isEmpty, aCore == bCore { return 0.92 }

        let shorter = aCore.count <= bCore.count ? aCore : bCore
        let longer = aCore.count <= bCore.count ? bCore : aCore
        if shorter.count >= 3, longer.contains(shorter) { return 0.68 }

        let sim = levenshteinSimilarity(aCore, bCore)
        return sim >= 0.65 ? sim * 0.6 : 0
    }

    /// Generates deduplicated query variants: cleaned primary query first, then stripped-bracket /
    /// first-artist rescue query, plus original-script fallback when Trad->Simp modified the query.
    static func queryVariants(
        for track: TrackInfo, chineseCatalog: Bool, relaxed: Bool = TrackMatch.relaxedSearch
    ) -> [(title: String, artist: String)] {
        let rawTitle = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTitle.isEmpty else { return [] }

        func adapt(_ value: String) -> String {
            chineseCatalog ? toSimplifiedPreservingJapanese(value) : value
        }

        let cleanedTitle = adapt(stripDecorations(rawTitle))
        let core = adapt(coreTitle(rawTitle))
        let primaryArtist = adapt(rawArtist)
        let firstArtist = adapt(splitArtists(rawArtist).first ?? rawArtist)

        var variants: [(String, String)] = []
        var seen: Set<String> = []
        func add(_ t: String, _ a: String) {
            let tt = collapseSpaces(t)
            let aa = collapseSpaces(a)
            guard !tt.isEmpty else { return }
            let key = "\(tt.lowercased())|\(aa.lowercased())"
            if seen.insert(key).inserted { variants.append((tt, aa)) }
        }

        add(cleanedTitle, primaryArtist)
        add(core, firstArtist)
        if relaxed {
            let base = adapt(baseTitle(rawTitle))
            add(base, primaryArtist)
            add(base, firstArtist)
        }
        if chineseCatalog {
            add(rawTitle, rawArtist)
        } else {
            add(core, primaryArtist)
        }
        return Array(variants.prefix(relaxed ? 4 : 3))
    }

    /// Scores candidate metadata before downloading full lyrics. Returns `nil` when rejected by hard gates.
    static func metadataScore(
        track: TrackInfo,
        candidateTitle: String,
        candidateArtists: [String],
        candidateAlbum: String,
        candidateDuration seconds: Double,
        relaxed: Bool = TrackMatch.relaxedSearch
    ) -> Double? {
        guard !candidateTitle.isEmpty, (0...TimedText.maxSeconds).contains(seconds) else { return nil }
        let tSim = titleSimilarity(track.title, candidateTitle, relaxed: relaxed)
        let aSim: Double
        if track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard tSim >= (relaxed ? 0.85 : 0.92) else { return nil }
            aSim = 0
        } else {
            guard tSim >= 0.72 else { return nil }
            aSim = artistSimilarity(track.artist, candidateArtists)
            guard aSim >= (relaxed ? 0.65 : 0.75) else { return nil }
        }

        let mismatched = versionMismatch(
            trackTitle: track.title,
            trackAlbum: track.album,
            candidateTitle: candidateTitle,
            candidateAlbum: candidateAlbum
        )
        if !relaxed && mismatched { return nil }

        let durationPenalty: Double
        if track.duration > 0, seconds.isFinite, seconds > 0 {
            let diff = abs(track.duration - seconds)
            if relaxed {
                durationPenalty = min(diff * 2, 40.0)
            } else {
                guard diff <= maxDurationDifference else { return nil }
                durationPenalty = diff * 4
            }
        } else if seconds.isFinite, seconds >= 0 {
            durationPenalty = 0
        } else {
            return nil
        }

        let versionPenalty = (relaxed && mismatched) ? 35.0 : 0.0
        let albumSim = albumSimilarity(track.album, candidateAlbum)
        return tSim * 100 + aSim * 60 + albumSim * 45 - durationPenalty - versionPenalty
    }

    static func levenshteinSimilarity(_ a: String, _ b: String) -> Double {
        if a == b { return 1.0 }
        let lhs = Array(a)
        let rhs = Array(b)
        let maxLen = max(lhs.count, rhs.count)
        guard maxLen > 0 else { return 0 }
        // Fast reject when length gap alone makes high similarity impossible.
        if abs(lhs.count - rhs.count) * 2 > maxLen { return 0 }
        if maxLen > 120 { return 0 }

        var prev = Array(0...rhs.count)
        var curr = Array(repeating: 0, count: rhs.count + 1)
        for i in 1...lhs.count {
            curr[0] = i
            for j in 1...rhs.count {
                let cost = lhs[i - 1] == rhs[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return max(0, 1.0 - Double(prev[rhs.count]) / Double(maxLen))
    }

    private static func collapseSpaces(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
