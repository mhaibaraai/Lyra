import Foundation

extension LyricRanking {
    // MARK: - Cross-Source Translation Borrowing

    /// Grafts Chinese translations from the best compatible donor onto a foreign-language winner
    /// that lacks translation, preserving the winner's word-by-word timestamps.
    static func borrowTranslation(into winner: LyricCandidate, from donors: [LyricCandidate]) -> LyricCandidate {
        guard isForeignLyric(winner.lyrics.lines), !hasUsableChineseTranslation(winner.lyrics.lines) else {
            return winner
        }

        let targetLines = winner.lyrics.lines
        let targetIndices = targetLines.indices.filter {
            !targetLines[$0].isBlank && !isCreditLine(targetLines[$0].text)
        }
        guard targetIndices.count >= 3 else { return winner }
        let targetNorms = targetIndices.map { TrackMatch.canonical(targetLines[$0].text) }

        for donor in donors {
            if Task.isCancelled { return winner }
            guard donor.lyrics.source != winner.lyrics.source,
                hasUsableChineseTranslation(donor.lyrics.lines)
            else { continue }

            let donorLines = donor.lyrics.lines
            let donorPairs: [(start: Double, norm: String, translation: String)] = donorLines.compactMap { line in
                guard !line.isBlank, !isCreditLine(line.text),
                    let tr = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
                    !isTranslationNotice(tr),
                    TrackMatch.containsHan(tr)
                else { return nil }
                let norm = TrackMatch.canonical(line.text)
                guard !norm.isEmpty else { return nil }
                return (line.start, norm, tr)
            }
            guard donorPairs.count >= 3 else { continue }

            let aligned = alignTranslations(
                targetLines: targetLines,
                targetIndices: targetIndices,
                targetNorms: targetNorms,
                donors: donorPairs
            )
            let minMatches = max(3, Int((Double(targetIndices.count) * 0.45).rounded(.up)))
            guard aligned.count >= minMatches else { continue }

            var merged = winner
            for (lineIndex, translation) in aligned {
                merged.lyrics.lines[lineIndex].translation = translation
            }
            let donorBase = donor.lyrics.source.components(separatedBy: " · ").first ?? donor.lyrics.source
            merged.lyrics.source = "\(winner.lyrics.source) · 含\(donorBase)译文"
            return merged
        }
        return winner
    }

    /// Monotonic LCS alignment on normalized lyrics text with timestamp-guided fuzzy fallback.
    private static func alignTranslations(
        targetLines: [Line],
        targetIndices: [Int],
        targetNorms: [String],
        donors: [(start: Double, norm: String, translation: String)]
    ) -> [(Int, String)] {
        let n = targetNorms.count
        let m = donors.count
        // Bound DP size to keep alignment instant even on very long medley tracks.
        guard n <= 350, m <= 350 else {
            return alignByTimestamp(
                targetLines: targetLines, targetIndices: targetIndices, targetNorms: targetNorms, donors: donors)
        }

        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in 1...n {
            if Task.isCancelled { return [] }
            for j in 1...m {
                if linesMatch(targetNorms[i - 1], donors[j - 1].norm) {
                    dp[i][j] = dp[i - 1][j - 1] + 1
                } else {
                    dp[i][j] = max(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }

        var matched: [(Int, String)] = []
        var i = n
        var j = m
        while i > 0 && j > 0 {
            if linesMatch(targetNorms[i - 1], donors[j - 1].norm) && dp[i][j] == dp[i - 1][j - 1] + 1 {
                matched.append((targetIndices[i - 1], donors[j - 1].translation))
                i -= 1
                j -= 1
            } else if dp[i - 1][j] >= dp[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        matched.reverse()
        if matched.count >= max(3, Int((Double(n) * 0.45).rounded(.up))) {
            return matched
        }
        return alignByTimestamp(
            targetLines: targetLines, targetIndices: targetIndices, targetNorms: targetNorms, donors: donors)
    }

    private static func alignByTimestamp(
        targetLines: [Line],
        targetIndices: [Int],
        targetNorms: [String],
        donors: [(start: Double, norm: String, translation: String)]
    ) -> [(Int, String)] {
        var matched: [(Int, String)] = []
        var first = 0
        for (pos, lineIndex) in targetIndices.enumerated() {
            if Task.isCancelled { return [] }
            let start = targetLines[lineIndex].start
            let norm = targetNorms[pos]
            var best: (dist: Double, tr: String)?
            while first < donors.count && donors[first].start < start - 0.8 { first += 1 }
            for donor in donors[first...] {
                if donor.start > start + 0.8 { break }
                let dist = abs(donor.start - start)
                guard dist <= 0.8 else { continue }
                guard linesMatch(norm, donor.norm, threshold: 0.55) else { continue }
                if let currentBest = best {
                    if dist < currentBest.dist { best = (dist, donor.translation) }
                } else {
                    best = (dist, donor.translation)
                }
            }
            if let best { matched.append((lineIndex, best.tr)) }
        }
        return matched
    }

    private static func linesMatch(_ a: String, _ b: String, threshold: Double = 0.72) -> Bool {
        if a.isEmpty || b.isEmpty { return false }
        if a == b { return true }
        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a
        if shorter.count >= 4, longer.contains(shorter), Double(shorter.count) / Double(longer.count) >= 0.72 {
            return true
        }
        return TrackMatch.levenshteinSimilarity(a, b) >= threshold
    }
}
