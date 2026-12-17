import Foundation

/// Evaluates synced lyric quality, detects language/translation fitness, computes cross-source
/// text consensus, and borrows Chinese translations onto word-synced winners when missing.
enum LyricRanking {
    enum DominantScript: Equatable {
        case chinese
        case japanese
        case korean
        case latin
        case other
    }

    private static let creditLineRegex = try! NSRegularExpression(
        pattern:
            #"(?i)^\s*(?:作词|作詞|作曲|编曲|編曲|制作人|製作人|混音|母带|录音|和声|吉他|贝斯|鼓|键盘|弦乐|监制|统筹|出品|发行|词|曲|演唱|歌手|歌词|翻译|翻譯|lyricist|composer|arranger|producer|mixed\s+by|mastered\s+by|written\s+by)\s*[:：\-]\s*"#
    )

    private static let translationNoticeFragments = [
        "本歌词", "版权所有", "未经许可", "腾讯音乐", "网易云音乐", "酷狗音乐", "翻译贡献",
        "tme", "著作权", "翻译作品", "享有本翻译",
    ]

    // MARK: - Quality Gates

    /// Rejects empty, instrumental-only, credit-only, and fake-timestamped lyrics.
    static func isValidSynced(_ lines: [Line]) -> Bool {
        guard lines.allSatisfy(\.isValid) else { return false }
        let nonBlank = lines.filter { !$0.isBlank }
        guard !nonBlank.isEmpty, !MediaFilter.instrumental(lines) else { return false }

        let contentLines = nonBlank.filter { !isCreditLine($0.text) }
        guard !contentLines.isEmpty else { return false }

        // For real multi-line lyrics (4+ lines), require real time progression
        // so plain text stuffed under [00:00.00] is filtered out.
        if nonBlank.count >= 4 {
            let distinctTimes = Set(nonBlank.map { Int(($0.start * 10).rounded()) })
            guard distinctTimes.count >= 3 else { return false }
            guard Double(distinctTimes.count) / Double(nonBlank.count) >= 0.45 else { return false }
            let lastStart = nonBlank.map(\.start).max() ?? 0
            guard lastStart > 1.0 else { return false }
            // Reject pure credit sheets masquerading as lyrics.
            if contentLines.count < 2 && nonBlank.count >= 4 { return false }
        }
        return true
    }

    static func isCreditLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let ns = trimmed as NSString
        return creditLineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) != nil
    }

    static func isTranslationNotice(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "//" { return true }
        let lower = trimmed.lowercased()
        return translationNoticeFragments.contains { lower.contains($0) }
    }

    // MARK: - Language & Translation Detection

    static func dominantScript(of lines: [Line]) -> DominantScript {
        let sample = lines.filter { !$0.isBlank && !isCreditLine($0.text) }.map(\.text).joined(separator: " ")
        return dominantScript(ofText: sample)
    }

    static func dominantScript(ofText text: String) -> DominantScript {
        var han = 0
        var kana = 0
        var hangul = 0
        var latin = 0
        var letters = 0

        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                han += 1
                letters += 1
            } else if (0x3040...0x309F).contains(v) || (0x30A0...0x30FF).contains(v) {
                kana += 1
                letters += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangul += 1
                letters += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) || (0x00C0...0x024F).contains(v) {
                latin += 1
                letters += 1
            } else if CharacterSet.letters.contains(scalar) {
                letters += 1
            }
        }
        guard letters > 0 else { return .other }
        let total = Double(letters)
        if Double(kana) / total >= 0.05 { return .japanese }
        if Double(hangul) / total >= 0.10 { return .korean }
        if Double(han) / total >= 0.35 { return .chinese }
        if Double(latin) / total >= 0.40 { return .latin }
        return .other
    }

    static func isForeignLyric(_ lines: [Line]) -> Bool {
        let script = dominantScript(of: lines)
        return script != .chinese && script != .other
    }

    static func hasUsableChineseTranslation(_ lines: [Line]) -> Bool {
        let content = lines.filter { !$0.isBlank && !isCreditLine($0.text) }
        guard !content.isEmpty else { return false }
        var validCount = 0
        for line in content {
            guard let tr = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines),
                !isTranslationNotice(tr),
                TrackMatch.containsHan(tr),
                TrackMatch.canonical(tr) != TrackMatch.canonical(line.text)
            else { continue }
            validCount += 1
        }
        let minLines = content.count >= 6 ? 3 : 1
        return validCount >= minLines && Double(validCount) / Double(content.count) >= 0.20
    }

    /// Checks whether a candidate genuinely carries multi-word karaoke timing rather than a single stray split.
    static func hasGenuineWordTiming(_ lines: [Line]) -> Bool {
        let content = lines.filter { !$0.isBlank && !isCreditLine($0.text) }
        guard !content.isEmpty else { return false }
        let timedLines = content.filter { $0.words.count > 1 }.count
        if content.count <= 2 { return timedLines >= 1 }
        return timedLines >= 2 && Double(timedLines) / Double(content.count) >= 0.30
    }

    // MARK: - Ranking & Consensus

    static func rank(_ candidates: [LyricCandidate], for track: TrackInfo) -> [LyricCandidate] {
        let valid = candidates.filter { isValidSynced($0.lyrics.lines) }
        guard valid.count > 1 else { return valid }

        let consensus = consensusScores(for: valid)
        let scripts = valid.map { dominantScript(of: $0.lyrics.lines) }
        let hasNonJapanesePeer = scripts.contains { $0 == .korean || $0 == .latin }
        let trackHintsJapanese =
            TrackMatch.containsKana(track.title) || TrackMatch.containsKana(track.artist)
            || TrackMatch.containsKana(track.album)
            || TrackMatch.versionTags(title: track.title, album: track.album).contains("lang:ja")

        let scored = valid.enumerated().map { idx, cand -> (LyricCandidate, Double) in
            let s = score(
                cand,
                index: idx,
                track: track,
                script: scripts[idx],
                consensus: consensus[idx],
                hasNonJapanesePeer: hasNonJapanesePeer,
                trackHintsJapanese: trackHintsJapanese
            )
            return (cand, s)
        }
        return scored.sorted { lhs, rhs in
            if abs(lhs.1 - rhs.1) > 0.001 { return lhs.1 > rhs.1 }
            return lhs.0.providerOrder < rhs.0.providerOrder
        }.map(\.0)
    }

    private static func score(
        _ candidate: LyricCandidate,
        index: Int,
        track: TrackInfo,
        script: DominantScript,
        consensus: Double,
        hasNonJapanesePeer: Bool,
        trackHintsJapanese: Bool
    ) -> Double {
        var total = 0.0
        let lines = candidate.lyrics.lines

        // 1. Metadata accuracy
        if candidate.isDirectIDMatch {
            total += 160
        } else {
            let tSim =
                candidate.matchedTitle.isEmpty ? 0.85 : TrackMatch.titleSimilarity(track.title, candidate.matchedTitle)
            let aSim =
                candidate.matchedArtist.isEmpty
                ? 0.85 : TrackMatch.artistSimilarity(track.artist, [candidate.matchedArtist])
            let albSim = TrackMatch.albumSimilarity(track.album, candidate.matchedAlbum)
            total += tSim * 120 + aSim * 100 + albSim * 160

            if TrackMatch.versionMismatch(
                trackTitle: track.title,
                trackAlbum: track.album,
                candidateTitle: candidate.matchedTitle,
                candidateAlbum: candidate.matchedAlbum
            ) {
                total -= 500
            }
        }

        // 2. Duration & timeline fitness
        if track.duration > 0 {
            if candidate.reportedDuration > 0 {
                let diff = abs(track.duration - candidate.reportedDuration)
                if diff <= 2 {
                    total += 120
                } else if diff <= 5 {
                    total += 70
                } else if diff <= 10 {
                    total += 20
                } else {
                    total -= 400
                }
            }
            if let last = lines.filter({ !$0.isBlank }).map(\.start).max() {
                if last > track.duration + 8 {
                    total -= 500
                } else if last >= track.duration * 0.45 && last <= track.duration + 5 {
                    total += 120
                } else if track.duration > 60 && last < track.duration * 0.30 {
                    total -= 220
                }
            }
        }

        // 3. Synced progress priority: word-synced >> line-synced
        if hasGenuineWordTiming(lines) {
            total += 400
        } else {
            total += 120
        }

        // 4. Foreign-language Chinese translation priority
        let foreign = script != .chinese && script != .other
        if foreign, hasUsableChineseTranslation(lines) {
            total += 180
        }

        // 5. Wrong-language / pure-Chinese-translation-as-original guards
        if script == .japanese, !trackHintsJapanese, hasNonJapanesePeer, consensus < 0.35 {
            total -= 360
        }
        let trackLooksForeign =
            !TrackMatch.containsHan(track.title) && !TrackMatch.containsHan(track.artist)
            && !track.title.isEmpty
        if script == .chinese, trackLooksForeign, consensus < 0.30, hasNonJapanesePeer {
            total -= 320
        }

        // 6. Cross-source content consensus
        total += consensus * 180

        // 7. Gentle tie-breaker from user's configured provider order
        total -= Double(candidate.providerOrder) * 0.5
        return total
    }

    /// Computes normalized 3-gram Jaccard consensus against independent providers (0.0...1.0).
    static func consensusScores(for candidates: [LyricCandidate]) -> [Double] {
        let shingles = candidates.map { textShingles($0.lyrics.lines) }
        var scores = Array(repeating: 0.0, count: candidates.count)
        for i in candidates.indices {
            guard !shingles[i].isEmpty else { continue }
            var bestPeer = 0.0
            var agreeingProviders: Set<String> = []
            for j in candidates.indices where i != j {
                guard candidates[i].lyrics.source != candidates[j].lyrics.source, !shingles[j].isEmpty else { continue }
                let sim = jaccard(shingles[i], shingles[j])
                if sim > bestPeer { bestPeer = sim }
                if sim >= 0.30 { agreeingProviders.insert(candidates[j].lyrics.source) }
            }
            if agreeingProviders.count >= 2 {
                scores[i] = min(1.0, bestPeer + 0.25)
            } else if agreeingProviders.count == 1 {
                scores[i] = bestPeer
            }
        }
        return scores
    }

    private static func textShingles(_ lines: [Line]) -> Set<String> {
        let content = lines.filter { !$0.isBlank && !isCreditLine($0.text) }
        let joined = content.map { TrackMatch.canonical($0.text) }.joined()
        let chars = Array(joined)
        guard chars.count >= 3 else { return chars.isEmpty ? [] : [joined] }
        var set: Set<String> = []
        let limit = min(chars.count - 2, 400)
        for i in 0..<limit {
            set.insert(String(chars[i..<(i + 3)]))
        }
        return set
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        let inter = a.intersection(b).count
        let union = a.count + b.count - inter
        guard union > 0 else { return 0 }
        return Double(inter) / Double(union)
    }
}
