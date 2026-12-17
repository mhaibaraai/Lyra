import Foundation

protocol LyricsProvider: Sendable {
    var name: String { get }
    /// 找到返回最佳单条歌词；确认没有返回 nil；网络等错误抛出。
    func fetch(_ track: TrackInfo) async throws -> Lyrics?
    /// 返回最多 `limit` 条候选歌词，供并发打分、跨源互证与手动选择。
    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate]
}

extension LyricsProvider {
    func fetch(_ track: TrackInfo) async throws -> Lyrics? {
        try await search(track, limit: 1).first?.lyrics
    }

    func search(_ track: TrackInfo, limit: Int) async throws -> [LyricCandidate] {
        guard limit > 0, let lyrics = try await fetch(track) else { return [] }
        return [
            LyricCandidate(
                lyrics: lyrics,
                matchedTitle: lyrics.matchedTitle ?? track.title,
                matchedArtist: lyrics.matchedArtist ?? track.artist,
                matchedAlbum: lyrics.matchedAlbum ?? track.album,
                reportedDuration: track.duration
            )
        ]
    }
}
