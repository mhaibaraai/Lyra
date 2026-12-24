import Foundation
import Security

extension Notification.Name {
    static let lyraAppleMusicSessionDidChange = Notification.Name("app.lyra.appleMusicSessionDidChange")
}

enum AppleMusicAuthError: Error, Equatable, Sendable {
    case invalidToken
    case unauthorized
    case developerTokenUnavailable
    case badResponse
    case keychainFailure(OSStatus)
}

enum AppleMusicSessionState: Equatable, Sendable {
    case disconnected
    case connected(storefront: String)
    case expired
}

protocol AppleMusicTokenStore: Sendable {
    func loadToken() -> String?
    func saveToken(_ token: String) throws
    func deleteToken()
}

/// Stores only the user's Apple Music media-user-token inside macOS Keychain.
/// Never writes credentials to UserDefaults or logs.
struct AppleMusicKeychain: AppleMusicTokenStore {
    let service = "app.lyra.Lyra"
    let account = "apple-music-user-token"

    func loadToken() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
            let token = String(data: data, encoding: .utf8), !token.isEmpty
        else { return nil }
        return token
    }

    func saveToken(_ token: String) throws {
        let encoded = Data(token.utf8)
        let matchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let updateAttributes: [String: Any] = [
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let updateStatus = SecItemUpdate(matchQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus != errSecItemNotFound {
            throw AppleMusicAuthError.keychainFailure(updateStatus)
        }
        var addQuery = matchQuery
        addQuery[kSecValueData as String] = encoded
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw AppleMusicAuthError.keychainFailure(addStatus)
        }
    }

    func deleteToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

actor AppleMusicSession {
    static let shared = AppleMusicSession()

    private static let storefrontKey = "appleMusic.storefront"
    private static let expiredKey = "appleMusic.expired"
    private static let browseURL = URL(string: "https://music.apple.com/us/browse")!
    private static let storefrontURL = URL(string: "https://amp-api.music.apple.com/v1/me/storefront")!
    private static let jwtRegex = try! NSRegularExpression(
        pattern: #"(eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})"#
    )
    private static let indexAssetRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:src|href)="(/assets/index[^"]+\.js)""#
    )

    private struct StorefrontResponse: Decodable {
        struct Item: Decodable { let id: String }
        let data: [Item]?
    }

    private let tokenStore: AppleMusicTokenStore
    private nonisolated(unsafe) let defaults: UserDefaults
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private var cachedDevToken: String?
    private var cachedDevExpiry: Date?

    init(
        tokenStore: AppleMusicTokenStore = AppleMusicKeychain(),
        defaults: UserDefaults = .standard,
        fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await Catalog.receive($0) }
    ) {
        self.tokenStore = tokenStore
        self.defaults = defaults
        self.fetch = fetch
    }

    var state: AppleMusicSessionState {
        guard let token = tokenStore.loadToken(), !token.isEmpty else { return .disconnected }
        if defaults.bool(forKey: Self.expiredKey) { return .expired }
        let sf = defaults.string(forKey: Self.storefrontKey) ?? "us"
        return .connected(storefront: sf)
    }

    func userToken() -> String? {
        guard let token = tokenStore.loadToken(), !token.isEmpty else { return nil }
        return token
    }

    func storefront() -> String {
        defaults.string(forKey: Self.storefrontKey) ?? "us"
    }

    static func sanitizeUserToken(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("media-user-token=") {
            value = String(value.dropFirst("media-user-token=".count))
        }
        while value.hasSuffix(";") { value.removeLast() }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'").union(.whitespacesAndNewlines))
        guard !value.isEmpty, value.utf8.count <= 4096 else { return nil }
        let valid = value.unicodeScalars.allSatisfy { $0.isASCII && $0.value >= 0x21 && $0.value <= 0x7E }
        return valid ? value : nil
    }

    static func selectDeveloperToken(from text: String, now: Date = Date()) -> (token: String, expiry: Date?)? {
        let ns = text as NSString
        let matches = jwtRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var candidates: [(token: String, expiry: Date?, score: Int, restricted: Bool, expired: Bool)] = []
        var seen: Set<String> = []

        for match in matches {
            let token = ns.substring(with: match.range(at: 1))
            guard seen.insert(token).inserted else { continue }
            let parts = token.split(separator: ".")
            guard parts.count == 3,
                let header = decodeBase64URLJSON(String(parts[0])),
                let payload = decodeBase64URLJSON(String(parts[1])),
                (header["alg"] as? String) == "ES256"
            else { continue }

            let kid = header["kid"] as? String
            let restricted = payload["origin"] != nil
            let origins = payload["root_https_origin"] as? [String] ?? []
            let expDate =
                (payload["exp"] as? Double).map(Date.init(timeIntervalSince1970:))
                ?? (payload["exp"] as? Int).map { Date(timeIntervalSince1970: Double($0)) }
            let expired = expDate.map { $0 <= now } ?? false

            var score = 0
            if kid == "WebPlayKid" { score += 100 }
            if !restricted { score += 50 }
            if origins.contains("apple.com") { score += 25 }
            if !expired { score += 10 }
            candidates.append((token, expDate, score, restricted, expired))
        }

        guard !candidates.isEmpty else { return nil }
        let fresh = candidates.filter { !$0.expired }
        let pool1 = fresh.isEmpty ? candidates : fresh
        let unrestricted = pool1.filter { !$0.restricted }
        let pool2 = unrestricted.isEmpty ? pool1 : unrestricted
        guard let best = pool2.max(by: { $0.score < $1.score }) else { return nil }
        return (best.token, best.expiry)
    }

    func developerToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let cached = cachedDevToken,
            cachedDevExpiry == nil || cachedDevExpiry! > Date().addingTimeInterval(300)
        {
            return cached
        }
        var htmlReq = URLRequest(url: Self.browseURL, timeoutInterval: 8)
        htmlReq.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
        let (htmlData, htmlResp) = try await fetch(htmlReq)
        guard let htmlHTTP = htmlResp as? HTTPURLResponse, htmlHTTP.statusCode == 200 else {
            throw AppleMusicAuthError.developerTokenUnavailable
        }
        let html = String(decoding: htmlData, as: UTF8.self)
        let ns = html as NSString
        guard
            let match = Self.indexAssetRegex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length))
        else {
            throw AppleMusicAuthError.developerTokenUnavailable
        }
        let assetPath = ns.substring(with: match.range(at: 1))
        guard assetPath.hasPrefix("/assets/"), !assetPath.contains(".."),
            let jsURL = URL(string: "https://music.apple.com" + assetPath)
        else { throw AppleMusicAuthError.developerTokenUnavailable }

        let jsReq = URLRequest(url: jsURL, timeoutInterval: 12)
        let (jsData, jsResp) = try await fetch(jsReq)
        guard let jsHTTP = jsResp as? HTTPURLResponse, jsHTTP.statusCode == 200,
            let picked = Self.selectDeveloperToken(from: String(decoding: jsData, as: UTF8.self))
        else { throw AppleMusicAuthError.developerTokenUnavailable }

        cachedDevToken = picked.token
        cachedDevExpiry = picked.expiry
        return picked.token
    }

    func connect(userToken raw: String) async throws -> String {
        guard let clean = Self.sanitizeUserToken(raw) else {
            throw AppleMusicAuthError.invalidToken
        }
        let sf = try await validateStorefront(userToken: clean)
        try tokenStore.saveToken(clean)
        defaults.set(sf, forKey: Self.storefrontKey)
        defaults.set(false, forKey: Self.expiredKey)
        await notifyChange()
        return sf
    }

    func disconnect() async {
        tokenStore.deleteToken()
        defaults.removeObject(forKey: Self.storefrontKey)
        defaults.removeObject(forKey: Self.expiredKey)
        await notifyChange()
    }

    func markExpired() async {
        defaults.set(true, forKey: Self.expiredKey)
        await notifyChange()
    }

    private func validateStorefront(userToken: String) async throws -> String {
        for attempt in 0..<2 {
            let devToken = try await developerToken(forceRefresh: attempt > 0)
            var req = URLRequest(url: Self.storefrontURL, timeoutInterval: 8)
            req.setValue("Bearer \(devToken)", forHTTPHeaderField: "Authorization")
            req.setValue(userToken, forHTTPHeaderField: "media-user-token")
            req.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
            req.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
            let (data, resp) = try await fetch(req)
            guard let http = resp as? HTTPURLResponse else {
                throw AppleMusicAuthError.badResponse
            }
            if http.statusCode == 401 && attempt == 0 { continue }
            if http.statusCode == 401 || http.statusCode == 403 {
                throw AppleMusicAuthError.unauthorized
            }
            guard http.statusCode == 200 else {
                throw AppleMusicAuthError.badResponse
            }
            let decoded = try JSONDecoder().decode(StorefrontResponse.self, from: data)
            guard let rawID = decoded.data?.first?.id.lowercased(),
                rawID.count == 2,
                rawID.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.lowercaseLetters.contains($0) })
            else { throw AppleMusicAuthError.badResponse }
            return rawID
        }
        throw AppleMusicAuthError.unauthorized
    }

    private func notifyChange() async {
        await MainActor.run {
            NotificationCenter.default.post(name: .lyraAppleMusicSessionDidChange, object: nil)
        }
    }

    private static func decodeBase64URLJSON(_ segment: String) -> [String: Any]? {
        var b64 = segment.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 { b64 += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
