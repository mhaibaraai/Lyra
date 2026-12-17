import Foundation

/// Shared stateless HTTPS client across all lyric providers.
/// Reusing a single ephemeral URLSession prevents leaking connection pools and threads
/// while strictly keeping cookies and disk caches disabled.
struct Catalog: Sendable {
    static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = [
            "User-Agent":
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        ]
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config)
    }()

    static func receive(_ request: URLRequest, limit: Int = 32_000_000) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        try QueryScope.current?.check()
        let (stream, response) = try await sharedSession.bytes(for: request)
        defer { stream.task.cancel() }
        guard response.expectedContentLength <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            if data.count.isMultiple(of: 16384) {
                try Task.checkCancellation()
                try QueryScope.current?.check()
            }
            data.append(byte)
        }
        return (data, response)
    }

    let host: String
    let origin: String?
    let timeout: TimeInterval

    init(host: String, origin: String? = nil, timeout: TimeInterval = 6) {
        self.host = host
        self.origin = origin
        self.timeout = timeout
    }

    func read(_ path: String, _ parameters: [String: String] = [:], headers: [String: String] = [:]) async throws
        -> Data
    {
        guard let data = try await optionalFile(path, parameters, headers: headers) else {
            throw URLError(.resourceUnavailable)
        }
        return data
    }

    func optionalFile(_ path: String, _ parameters: [String: String] = [:], headers: [String: String] = [:])
        async throws
        -> Data?
    {
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = path
        if !parameters.isEmpty {
            c.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = c.url else { throw URLError(.badURL) }
        return try await optionalURL(url, headers: headers)
    }

    func postForm(
        _ path: String,
        _ parameters: [String: String],
        headers: [String: String] = [:]
    ) async throws -> Data {
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = path
        guard let url = c.url else { throw URLError(.badURL) }
        var form = URLComponents()
        form.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        let body = form.percentEncodedQuery?.data(using: .utf8) ?? Data()
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        if let origin { request.setValue(origin, forHTTPHeaderField: "Referer") }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await Self.receive(request, limit: 16_000_000)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func optionalURL(_ url: URL, headers: [String: String] = [:]) async throws -> Data? {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if let origin { request.setValue(origin, forHTTPHeaderField: "Referer") }
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await Self.receive(request)
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func readURL(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        guard let data = try await optionalURL(url, headers: headers) else { throw URLError(.resourceUnavailable) }
        return data
    }
}

/// Recognizes both Swift structured concurrency cancellation and URLSession cancellation (-999).
func isCancellationError(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let urlError = error as? URLError, urlError.code == .cancelled { return true }
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
}

/// Runs async transforms over a small ordered list concurrently while preserving input rank order.
func concurrentCompactMap<Input: Sendable, Output: Sendable>(
    _ items: [Input],
    transform: @escaping @Sendable (Input) async throws -> Output?
) async throws -> [Output] {
    try Task.checkCancellation()
    return try await withThrowingTaskGroup(of: (Int, Output?).self) { group in
        for (idx, item) in items.enumerated() {
            group.addTask {
                try Task.checkCancellation()
                return (idx, try await transform(item))
            }
        }
        var collected: [(Int, Output)] = []
        var failure: Error?
        while let result = await group.nextResult() {
            switch result {
            case .success(let (idx, value)):
                if let value { collected.append((idx, value)) }
            case .failure(let error):
                if isCancellationError(error) { throw error }
                failure = error
            }
        }
        try Task.checkCancellation()
        if collected.isEmpty, let failure { throw failure }
        return collected.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// Lightweight in-memory circuit breaker so consistently unreachable or rate-limited providers
/// enter a temporary cooldown during automatic playback instead of repeatedly stalling queries.
actor SourceCircuitBreaker {
    static let shared = SourceCircuitBreaker()

    private struct State {
        var consecutiveFailures = 0
        var openUntil: Date = .distantPast
    }

    private let failureThreshold: Int
    private let cooldown: TimeInterval
    private var states: [String: State] = [:]

    init(failureThreshold: Int = 3, cooldown: TimeInterval = 300) {
        self.failureThreshold = failureThreshold
        self.cooldown = cooldown
    }

    func isOpen(for source: String, now: Date = Date()) -> Bool {
        guard let state = states[source] else { return false }
        return now < state.openUntil
    }

    func recordSuccess(for source: String) {
        states[source] = State()
    }

    func recordFailure(for source: String, now: Date = Date()) {
        var state = states[source] ?? State()
        state.consecutiveFailures += 1
        if state.consecutiveFailures >= failureThreshold {
            state.openUntil = now.addingTimeInterval(cooldown)
        }
        states[source] = state
    }

    func reset() {
        states.removeAll()
    }
}
