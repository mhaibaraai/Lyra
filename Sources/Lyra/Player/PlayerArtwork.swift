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
        fetch: @Sendable () async -> PlayerArtwork?
    ) async -> ProcessedArtwork? {
        if let hit = cached(for: key) { return hit }
        guard !Task.isCancelled, let source = await fetch(), !Task.isCancelled else { return nil }

        let rawData: Data?
        switch source {
        case .data(let data):
            rawData = (1...Self.maxLocalBytes).contains(data.count) ? data : nil
        case .url(let url):
            guard allowRemote, Self.isAllowedArtworkURL(url) else { return nil }
            rawData = try? await download(url)
        }

        guard !Task.isCancelled, let rawData, let decoded = Self.decode(rawData) else { return nil }
        store(decoded, for: key)
        return decoded
    }

    func clear() {
        cache.removeAll()
        order.removeAll()
    }

    static func isAllowedArtworkURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        let allowedRoots = ["scdn.co", "spotifycdn.com"]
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
