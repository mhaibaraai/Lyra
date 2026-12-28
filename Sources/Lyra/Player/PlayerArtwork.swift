import CoreGraphics
import Foundation
import ImageIO

enum PlayerArtwork: Equatable, Sendable {
    case data(Data)
    case url(URL)
}

struct ArtworkPalette: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    /// Relative luminance in sRGB [0, 1].
    var luminance: Double {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    /// Prefer dark text on bright pastel panels and light text on deep/saturated panels.
    var prefersDarkText: Bool {
        luminance > 0.56
    }

    static let fallback = ArtworkPalette(red: 0.14, green: 0.15, blue: 0.18)
}

struct ProcessedArtwork: Sendable {
    let cgImage: CGImage
    let palette: ArtworkPalette
}

/// Bounded in-memory artwork decoder and cache.
/// Decoding, downsampling, and dominant-color sampling run off the main actor.
actor ArtworkLoader {
    static let shared = ArtworkLoader()
    static let maxRemoteBytes = 5_000_000
    static let maxLocalBytes = 16_000_000
    static let maxPixelSize = 600

    private let maxEntries: Int
    private let download: @Sendable (URL) async throws -> Data
    private var cache: [String: ProcessedArtwork] = [:]
    private var order: [String] = []

    init(
        maxEntries: Int = 24,
        download: @escaping @Sendable (URL) async throws -> Data = ArtworkLoader.defaultDownload
    ) {
        self.maxEntries = max(1, maxEntries)
        self.download = download
    }

    func cached(for key: String) -> ProcessedArtwork? {
        guard let hit = cache[key] else { return nil }
        touch(key)
        return hit
    }

    func load(
        for key: String,
        allowRemote: Bool,
        fetch: @Sendable () async -> PlayerArtwork?,
        fallback: (@Sendable () async -> URL?)? = nil
    ) async -> ProcessedArtwork? {
        if let hit = cached(for: key) { return hit }
        guard !Task.isCancelled else { return nil }

        if let source = await fetch(), !Task.isCancelled,
            let decoded = await resolve(source, allowRemote: allowRemote)
        {
            store(decoded, for: key)
            return decoded
        }

        guard !Task.isCancelled, allowRemote, let fallback,
            let fallbackURL = await fallback(), !Task.isCancelled,
            let decoded = await resolve(.url(fallbackURL), allowRemote: true)
        else { return nil }

        store(decoded, for: key)
        return decoded
    }

    private func resolve(_ source: PlayerArtwork, allowRemote: Bool) async -> ProcessedArtwork? {
        let rawData: Data?
        switch source {
        case .data(let data):
            rawData = (1...Self.maxLocalBytes).contains(data.count) ? data : nil
        case .url(let url):
            guard allowRemote, Self.isAllowedArtworkURL(url) else { return nil }
            rawData = try? await download(url)
        }
        guard !Task.isCancelled, let rawData else { return nil }
        return Self.decode(rawData)
    }

    func clear() {
        cache.removeAll()
        order.removeAll()
    }

    static func isAllowedArtworkURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        let allowedRoots = ["scdn.co", "spotifycdn.com", "mzstatic.com"]
        return allowedRoots.contains { root in
            host == root || host.hasSuffix("." + root)
        }
    }

    static func defaultDownload(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await Catalog.receive(request, limit: maxRemoteBytes)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    static func decode(_ data: Data, maxPixelSize: Int = ArtworkLoader.maxPixelSize) -> ProcessedArtwork? {
        guard !data.isEmpty,
            let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let palette = extractPalette(from: image)
        return ProcessedArtwork(cgImage: image, palette: palette)
    }

    static func extractPalette(from image: CGImage) -> ArtworkPalette {
        let side = 16
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: side * bytesPerRow)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let ctx = CGContext(
                    data: buffer.baseAddress,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

            return true
        }
        guard rendered else { return .fallback }

        var rSum = 0.0
        var gSum = 0.0
        var bSum = 0.0
        var weightSum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            guard a > 0.1 else { continue }
            let r = Double(pixels[i]) / 255.0 / a
            let g = Double(pixels[i + 1]) / 255.0 / a
            let b = Double(pixels[i + 2]) / 255.0 / a
            // Weight slightly toward the lower half of the artwork so the lyrics panel blends seamlessly.
            let row = (i / 4) / side
            let w = row >= side / 2 ? 1.35 : 0.85
            rSum += min(max(r, 0), 1) * w
            gSum += min(max(g, 0), 1) * w
            bSum += min(max(b, 0), 1) * w
            weightSum += w
        }
        guard weightSum > 0 else { return .fallback }
        let avgR = rSum / weightSum
        let avgG = gSum / weightSum
        let avgB = bSum / weightSum
        // Gently soften extremes so the lyrics backdrop stays calm and legible.
        let blend = 0.22
        let neutral = 0.48
        return ArtworkPalette(
            red: avgR * (1 - blend) + neutral * blend,
            green: avgG * (1 - blend) + neutral * blend,
            blue: avgB * (1 - blend) + neutral * blend
        )
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func store(_ value: ProcessedArtwork, for key: String) {
        cache[key] = value
        touch(key)
        while order.count > maxEntries {
            let evicted = order.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }
}

/// Public iTunes Search API fallback for tracks whose player IPC provides no artwork
/// (notably Apple Music catalog streaming `URL track` items where Music.app reports 0 artworks).
enum ITunesArtwork {
    struct SearchResponse: Decodable, Sendable {
        let results: [SearchItem]?
    }

    struct SearchItem: Decodable, Sendable {
        let trackName: String?
        let artistName: String?
        let collectionName: String?
        let trackTimeMillis: Double?
        let artworkUrl100: String?
        let artworkUrl60: String?
    }

    private static let artworkSizeSuffixRegex = try! NSRegularExpression(
        pattern: #"/\d+x\d+bb(\.[A-Za-z0-9]+)$"#
    )

    static func lookup(
        for track: TrackInfo,
        fetch: @Sendable (URL) async throws -> Data? = defaultSearchFetch
    ) async -> URL? {
        guard !track.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        for country in storefronts(for: track) {
            let variants = TrackMatch.queryVariants(for: track, chineseCatalog: country == "cn")
            for variant in variants.prefix(2) {
                guard !Task.isCancelled else { return nil }
                let term = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
                guard let url = makeSearchURL(term: term, country: country) else { continue }
                do {
                    guard let data = try await fetch(url), !Task.isCancelled else { continue }
                    let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
                    if let best = bestArtworkURL(for: track, from: decoded.results ?? []) {
                        return best
                    }
                } catch {
                    if isCancellationError(error) { return nil }
                }
            }
        }
        return nil
    }

    static func storefronts(for track: TrackInfo) -> [String?] {
        let sample = "\(track.title) \(track.artist)"
        if TrackMatch.containsKana(sample) { return ["jp", nil] }
        if TrackMatch.containsHan(sample) { return ["cn", nil] }
        return [nil, "cn"]
    }

    static func makeSearchURL(term: String, country: String?) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/search"
        var items = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10"),
        ]
        if let country {
            items.append(URLQueryItem(name: "country", value: country))
        }
        components.queryItems = items
        return components.url
    }

    static func bestArtworkURL(for track: TrackInfo, from items: [SearchItem]) -> URL? {
        var strictBest: (score: Double, url: URL)?
        var relaxedBest: (score: Double, url: URL)?
        let hasArtist = !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        for item in items {
            guard let title = item.trackName, !title.isEmpty,
                let rawArtwork = item.artworkUrl100 ?? item.artworkUrl60,
                let url = upgradedArtworkURL(from: rawArtwork)
            else { continue }

            let artist = item.artistName ?? ""
            let artists = artist.isEmpty ? [] : [artist]
            let album = item.collectionName ?? ""
            let duration = (item.trackTimeMillis ?? 0) / 1000

            if let score = TrackMatch.metadataScore(
                track: track,
                candidateTitle: title,
                candidateArtists: artists,
                candidateAlbum: album,
                candidateDuration: duration,
                relaxed: false
            ) {
                if strictBest == nil || score > strictBest!.score {
                    strictBest = (score, url)
                }
                continue
            }

            // Cover art is usually identical across single/album cuts whose durations differ slightly;
            // still enforce high title and artist similarity to avoid grabbing unrelated tracks.
            let tSim = TrackMatch.titleSimilarity(track.title, title, relaxed: true)
            let aSim = hasArtist ? TrackMatch.artistSimilarity(track.artist, artists) : 1.0
            guard tSim >= 0.85, aSim >= 0.85,
                let score = TrackMatch.metadataScore(
                    track: track,
                    candidateTitle: title,
                    candidateArtists: artists,
                    candidateAlbum: album,
                    candidateDuration: duration,
                    relaxed: true
                )
            else { continue }
            if relaxedBest == nil || score > relaxedBest!.score {
                relaxedBest = (score, url)
            }
        }
        return (strictBest ?? relaxedBest)?.url
    }

    static func upgradedArtworkURL(from raw: String, targetSize: Int = ArtworkLoader.maxPixelSize) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        let upgraded = artworkSizeSuffixRegex.stringByReplacingMatches(
            in: trimmed,
            range: range,
            withTemplate: "/\(targetSize)x\(targetSize)bb$1"
        )
        guard let url = URL(string: upgraded), ArtworkLoader.isAllowedArtworkURL(url) else {
            return nil
        }
        return url
    }

    static func defaultSearchFetch(_ url: URL) async throws -> Data? {
        try await Catalog(host: "itunes.apple.com", timeout: 5).optionalURL(url)
    }
}
