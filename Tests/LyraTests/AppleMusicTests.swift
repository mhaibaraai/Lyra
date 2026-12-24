import Foundation
import Testing

@testable import Lyra

private final class InMemoryTokenStore: AppleMusicTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?

    init(_ initial: String? = nil) { token = initial }

    func loadToken() -> String? { lock.withLock { token } }
    func saveToken(_ token: String) throws { lock.withLock { self.token = token } }
    func deleteToken() { lock.withLock { token = nil } }
}

private final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []

    func record(_ url: URL) { lock.withLock { urls.append(url) } }
    var all: [URL] { lock.withLock { urls } }
}

private func cleanupDefaults(suite: String) {
    UserDefaults.standard.removePersistentDomain(forName: suite)
}

private func httpResponse(_ url: URL, status: Int) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
}

private func base64URL(_ json: [String: Any]) throws -> String {
    let data = try JSONSerialization.data(withJSONObject: json)
    return data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

private func makeFakeJWT(kid: String, origin: String? = nil, exp: TimeInterval) throws -> String {
    let header: [String: Any] = ["typ": "JWT", "alg": "ES256", "kid": kid]
    var payload: [String: Any] = [
        "iss": "TEST",
        "iat": 1_700_000_000,
        "exp": Int(exp),
        "root_https_origin": ["apple.com"],
    ]
    if let origin { payload["origin"] = origin }
    return "\(try base64URL(header)).\(try base64URL(payload)).sig_\(kid)_1234567890"
}

@Test func timedTextParsesAppleMusicHeaderTranslationsAndIgnoresTransliterations() throws {
    let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <tt xmlns="http://www.w3.org/ns/ttml"
            xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <head>
            <metadata>
              <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">
                <transliterations>
                  <transliteration xml:lang="en-Latn">
                    <text for="L1">Ah-ah romaji</text>
                  </transliteration>
                </transliterations>
                <translations>
                  <translation type="subtitle" xml:lang="ja">
                    <text for="L1">日本語訳</text>
                  </translation>
                  <translation type="subtitle" xml:lang="zh-Hans">
                    <text for="L1">啊啊啊<span ttm:role="x-bg">（和声）</span></text>
                    <text for="L2">带着你的欲望来找我</text>
                  </translation>
                </translations>
              </iTunesMetadata>
            </metadata>
          </head>
          <body>
            <div>
              <p begin="00:10.000" end="00:14.000" itunes:key="L1">
                <span begin="00:10.000" end="00:12.000">Ah-ah </span>
                <span begin="00:12.000" end="00:14.000">ah</span>
              </p>
              <p begin="00:14.500" end="00:18.000" itunes:key="L2">
                <span begin="00:14.500" end="00:16.000">Bring me </span>
                <span begin="00:16.000" end="00:18.000">your desire</span>
              </p>
            </div>
          </body>
        </tt>
        """
    let lines = try TimedText.parse(Data(xml.utf8), fallbackTranslations: [:], preferredLanguage: "zh-Hans")
    #expect(lines.count == 2)
    #expect(lines[0].text == "Ah-ah ah")
    #expect(lines[0].words.count == 2)
    #expect(lines[0].translation == "啊啊啊")
    #expect(lines[1].translation == "带着你的欲望来找我")

    // Metadata-only fallback translations attach to base TTML lines by itunes:key.
    let baseTTML = """
        <tt xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <body>
            <p begin="1s" end="3s" itunes:key="L1">First line</p>
            <p begin="4s" end="6s" itunes:key="L2">Second line</p>
          </body>
        </tt>
        """
    let metaOnly = """
        <tt xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <head><metadata><iTunesMetadata><translations>
            <translation type="subtitle" xml:lang="zh-Hans">
              <text for="L1">第一句</text>
              <text for="L2">第二句</text>
            </translation>
          </translations></iTunesMetadata></metadata></head>
        </tt>
        """
    let extracted = TimedText.extractHeaderTranslations(from: Data(metaOnly.utf8), preferredLanguage: "zh-Hans")
    let merged = try TimedText.parse(
        Data(baseTTML.utf8), fallbackTranslations: extracted, preferredLanguage: "zh-Hans")
    #expect(merged[0].translation == "第一句")
    #expect(merged[1].translation == "第二句")
}

@Test func appleMusicTokenSanitizationAndDeveloperTokenSelection() throws {
    #expect(AppleMusicSession.sanitizeUserToken("  abc123token==  ") == "abc123token==")
    #expect(AppleMusicSession.sanitizeUserToken("media-user-token=\"xyz999\";") == "xyz999")
    #expect(AppleMusicSession.sanitizeUserToken("   ") == nil)
    #expect(AppleMusicSession.sanitizeUserToken("bad\ntoken") == nil)
    #expect(AppleMusicSession.sanitizeUserToken("has space") == nil)

    let future = Date().timeIntervalSince1970 + 86_400
    let past = Date().timeIntervalSince1970 - 3_600
    let restricted = try makeFakeJWT(kid: "RestrictedKid", origin: "https://embed.music.apple.com", exp: future)
    let expired = try makeFakeJWT(kid: "WebPlayKid", exp: past)
    let good = try makeFakeJWT(kid: "WebPlayKid", exp: future)
    let other = try makeFakeJWT(kid: "OtherKid", exp: future)

    let bundle = "const a='\(restricted)';const b='\(expired)';const c='\(other)';const d='\(good)';"
    let picked = try #require(AppleMusicSession.selectDeveloperToken(from: bundle))
    #expect(picked.token == good)
    #expect(picked.expiry != nil)
}

@Test func appleMusicSessionConnectDisconnectAndExpireLifecycle() async throws {
    let suite = "app.lyra.tests.appleMusic.\(UUID().uuidString)"
    defer { cleanupDefaults(suite: suite) }
    let tokenStore = InMemoryTokenStore()
    let goodDev = try makeFakeJWT(kid: "WebPlayKid", exp: Date().timeIntervalSince1970 + 3600)

    let session = AppleMusicSession(tokenStore: tokenStore, defaults: UserDefaults(suiteName: suite)!) { request in
        let url = request.url!
        if url.path == "/us/browse" {
            return (Data(#"<script src="/assets/index~abc.js"></script>"#.utf8), httpResponse(url, status: 200))
        }
        if url.path == "/assets/index~abc.js" {
            return (Data("const t='\(goodDev)';".utf8), httpResponse(url, status: 200))
        }
        if url.path == "/v1/me/storefront" {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(goodDev)")
            #expect(request.value(forHTTPHeaderField: "media-user-token") == "valid-token")
            let body = #"{"data":[{"id":"CN","type":"storefronts"}]}"#
            return (Data(body.utf8), httpResponse(url, status: 200))
        }
        return (Data(), httpResponse(url, status: 404))
    }

    #expect(await session.state == .disconnected)
    let sf = try await session.connect(userToken: "media-user-token=valid-token;")
    #expect(sf == "cn")
    #expect(await session.state == .connected(storefront: "cn"))
    #expect(tokenStore.loadToken() == "valid-token")

    await session.markExpired()
    #expect(await session.state == .expired)

    await session.disconnect()
    #expect(await session.state == .disconnected)
    #expect(tokenStore.loadToken() == nil)
}

@Test func appleMusicProviderFetchesBilingualWordSyncedAndFallsBackSafely() async throws {
    let suite1 = "app.lyra.tests.appleMusic.\(UUID().uuidString)"
    let suite2 = "app.lyra.tests.appleMusic.\(UUID().uuidString)"
    defer {
        cleanupDefaults(suite: suite1)
        cleanupDefaults(suite: suite2)
    }
    let devToken = try makeFakeJWT(kid: "WebPlayKid", exp: Date().timeIntervalSince1970 + 3600)
    let track = TrackInfo(
        title: "Disease (Apple Music Live)",
        artist: "Lady Gaga",
        album: "Apple Music Live: MAYHEM Requiem",
        duration: 231
    )

    // 1. Disconnected -> zero network requests, empty result.
    let disconnectedRecorder = RequestRecorder()
    let disconnectedSession = AppleMusicSession(
        tokenStore: InMemoryTokenStore(), defaults: UserDefaults(suiteName: suite1)!
    ) { req in
        disconnectedRecorder.record(req.url!)
        return (Data(), httpResponse(req.url!, status: 500))
    }
    let disconnectedProvider = AppleMusic(session: disconnectedSession) { req in
        disconnectedRecorder.record(req.url!)
        return (Data(), httpResponse(req.url!, status: 500))
    }
    #expect(try await disconnectedProvider.search(track, limit: 2).isEmpty)
    #expect(disconnectedRecorder.all.isEmpty)

    // 2. Connected -> searches catalog, fetches syllable-lyrics with header Chinese translations.
    let tokenStore = InMemoryTokenStore("user-tok")
    let connectedDefaults = UserDefaults(suiteName: suite2)!
    connectedDefaults.set("cn", forKey: "appleMusic.storefront")
    connectedDefaults.set(false, forKey: "appleMusic.expired")

    let searchJSON = """
        {
          "results": {
            "songs": {
              "data": [
                {
                  "id": "6768201779",
                  "attributes": {
                    "name": "Disease (Apple Music Live)",
                    "artistName": "Lady Gaga",
                    "albumName": "Apple Music Live: MAYHEM Requiem",
                    "durationInMillis": 231125,
                    "hasLyrics": true,
                    "hasTimeSyncedLyrics": true
                  }
                }
              ]
            }
          }
        }
        """
    let syllableTTML = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <head><metadata><iTunesMetadata><translations>
            <translation type="subtitle" xml:lang="zh-Hans">
              <text for="L1">啊啊啊啊</text>
              <text for="L2">带着你的欲望来找我</text>
              <text for="L3">如果你是个罪人</text>
              <text for="L4">我会给你信仰</text>
            </translation>
          </translations></iTunesMetadata></metadata></head>
          <body>
            <p begin="10s" end="14s" itunes:key="L1"><span begin="10s" end="12s">Ah </span><span begin="12s" end="14s">ah</span></p>
            <p begin="20s" end="24s" itunes:key="L2"><span begin="20s" end="22s">Bring me </span><span begin="22s" end="24s">your desire</span></p>
            <p begin="30s" end="34s" itunes:key="L3"><span begin="30s" end="32s">If you were </span><span begin="32s" end="34s">a sinner</span></p>
            <p begin="40s" end="44s" itunes:key="L4"><span begin="40s" end="42s">I'd make </span><span begin="42s" end="44s">you believe</span></p>
          </body>
        </tt>
        """
    let lyricJSON = try JSONSerialization.data(withJSONObject: [
        "data": [["attributes": ["ttml": syllableTTML]]]
    ])

    let sharedFetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { req in
        let url = req.url!
        if url.path == "/us/browse" {
            return (Data(#"<script src="/assets/index~1.js"></script>"#.utf8), httpResponse(url, status: 200))
        }
        if url.path == "/assets/index~1.js" {
            return (Data("'\(devToken)'".utf8), httpResponse(url, status: 200))
        }
        if url.path == "/v1/catalog/cn/search" {
            return (Data(searchJSON.utf8), httpResponse(url, status: 200))
        }
        if url.path == "/v1/catalog/cn/songs/6768201779/syllable-lyrics" {
            return (lyricJSON, httpResponse(url, status: 200))
        }
        return (Data(), httpResponse(url, status: 404))
    }

    let connectedSession = AppleMusicSession(
        tokenStore: tokenStore, defaults: UserDefaults(suiteName: suite2)!, fetch: sharedFetch)
    let connectedProvider = AppleMusic(session: connectedSession, preferredLanguage: "zh-Hans", fetch: sharedFetch)
    let found = try await connectedProvider.search(track, limit: 2)
    #expect(found.count == 1)
    #expect(found[0].lyrics.source == "Apple Music")
    #expect(found[0].lyrics.isWordSynced)
    #expect(found[0].lyrics.hasTranslation)
    #expect(found[0].lyrics.lines[1].translation == "带着你的欲望来找我")

    // 3. Falls back to /lyrics when /syllable-lyrics returns 404.
    let lineTTML = """
        <tt><body>
          <p begin="10s" end="14s">Line one</p>
          <p begin="20s" end="24s">Line two</p>
          <p begin="30s" end="34s">Line three</p>
          <p begin="40s" end="44s">Line four</p>
        </body></tt>
        """
    let lineJSON = try JSONSerialization.data(withJSONObject: ["data": [["attributes": ["ttml": lineTTML]]]])
    let fallbackProvider = AppleMusic(session: connectedSession) { req in
        let url = req.url!
        if url.path == "/v1/catalog/cn/search" {
            return (Data(searchJSON.utf8), httpResponse(url, status: 200))
        }
        if url.path.hasSuffix("/syllable-lyrics") {
            return (Data(), httpResponse(url, status: 404))
        }
        if url.path.hasSuffix("/lyrics") {
            return (lineJSON, httpResponse(url, status: 200))
        }
        return (Data(), httpResponse(url, status: 404))
    }
    let fallbackFound = try await fallbackProvider.search(track, limit: 2)
    #expect(fallbackFound.count == 1)
    #expect(!fallbackFound[0].lyrics.isWordSynced)
    #expect(fallbackFound[0].lyrics.lines.count == 4)

    // 4. Persistent 401 marks session expired and returns [] without throwing.
    let expiringProvider = AppleMusic(session: connectedSession) { req in
        (Data(), httpResponse(req.url!, status: 401))
    }
    let expiredResult = try await expiringProvider.search(track, limit: 2)
    #expect(expiredResult.isEmpty)
    #expect(await connectedSession.state == .expired)
}
