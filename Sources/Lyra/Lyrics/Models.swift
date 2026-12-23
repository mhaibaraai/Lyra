import Foundation

/// 统一歌词模型。行级歌词只有一个 Word，逐字歌词每个字一个 Word。
struct Word: Codable, Equatable, Sendable {
    var start: TimeInterval
    var end: TimeInterval
    var text: String
}

struct Line: Codable, Equatable, Sendable {
    var start: TimeInterval
    var end: TimeInterval
    var words: [Word]
    var translation: String?

    var text: String { words.map(\.text).joined() }
    var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // Keep malformed single-line files out of the main-thread text layout path.
    static let maxLineBytes = 16_384

    var isValid: Bool {
        guard text.utf8.count <= Self.maxLineBytes, (translation?.utf8.count ?? 0) <= Self.maxLineBytes else {
            return false
        }
        let range = 0...TimedText.maxSeconds
        return range.contains(start) && range.contains(end) && start <= end
            && words.allSatisfy { range.contains($0.start) && range.contains($0.end) && $0.start <= $0.end }
    }

    var cleanTranslation: String? {
        guard let t = translation?.trimmingCharacters(in: .whitespacesAndNewlines),
            !t.isEmpty,
            !LyricRanking.isTranslationNotice(t)
        else { return nil }
        return t
    }
}

struct LyricOrigin: Equatable, Sendable {
    let primary: String
    let translation: String?
}

struct Lyrics: Codable, Sendable {
    var lines: [Line]
    var source: String
    var translationSource: String?
    var origin: LyricOrigin { LyricOrigin(primary: source, translation: translationSource) }
    var fetchedAt: Date
    var matchedTitle: String?
    var matchedArtist: String?
    var matchedAlbum: String?

    init(
        lines: [Line],
        source: String,
        fetchedAt: Date,
        matchedTitle: String? = nil,
        matchedArtist: String? = nil,
        matchedAlbum: String? = nil
    ) {
        self.lines = lines
        self.source = source
        self.fetchedAt = fetchedAt
        self.matchedTitle = matchedTitle
        self.matchedArtist = matchedArtist
        self.matchedAlbum = matchedAlbum
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        lines = try fields.decode([Line].self, forKey: .lines)
        source = try fields.decode(String.self, forKey: .source)
        fetchedAt = try fields.decode(Date.self, forKey: .fetchedAt)
        matchedTitle = try fields.decodeIfPresent(String.self, forKey: .matchedTitle)
        matchedArtist = try fields.decodeIfPresent(String.self, forKey: .matchedArtist)
        matchedAlbum = try fields.decodeIfPresent(String.self, forKey: .matchedAlbum)
        translationSource = try fields.decodeIfPresent(String.self, forKey: .translationSource)
        // Older cached and pinned lyrics stored both provider names in a single label.
        if translationSource == nil, source.hasSuffix("译文"), let marker = source.range(of: " · 含") {
            let donor = source[marker.upperBound...].dropLast(2)
            if !donor.isEmpty {
                translationSource = String(donor)
                source = String(source[..<marker.lowerBound])
            }
        }
    }

    var isPlayable: Bool {
        lines.contains { !$0.isBlank } && lines.allSatisfy(\.isValid)
            && zip(lines, lines.dropFirst()).allSatisfy { $0.start <= $1.start }
    }

    var isWordSynced: Bool {
        lines.contains { $0.words.count > 1 }
    }

    var hasTranslation: Bool {
        lines.contains { $0.cleanTranslation != nil }
    }
}

/// 单个歌词来源返回的一条完整候选，供全局打分、跨源互证和借用译文使用。
struct LyricCandidate: Sendable {
    var lyrics: Lyrics
    var matchedTitle: String
    var matchedArtist: String
    var matchedAlbum: String
    var reportedDuration: Double
    var providerOrder: Int
    var isDirectIDMatch: Bool

    init(
        lyrics: Lyrics,
        matchedTitle: String = "",
        matchedArtist: String = "",
        matchedAlbum: String = "",
        reportedDuration: Double = 0,
        providerOrder: Int = 0,
        isDirectIDMatch: Bool = false
    ) {
        var copy = lyrics
        if copy.matchedTitle == nil, !matchedTitle.isEmpty { copy.matchedTitle = matchedTitle }
        if copy.matchedArtist == nil, !matchedArtist.isEmpty { copy.matchedArtist = matchedArtist }
        if copy.matchedAlbum == nil, !matchedAlbum.isEmpty { copy.matchedAlbum = matchedAlbum }
        self.lyrics = copy
        self.matchedTitle = matchedTitle
        self.matchedArtist = matchedArtist
        self.matchedAlbum = matchedAlbum
        self.reportedDuration = reportedDuration
        self.providerOrder = providerOrder
        self.isDirectIDMatch = isDirectIDMatch
    }
}
