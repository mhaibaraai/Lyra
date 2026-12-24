import SwiftUI
import WebKit

/// In-app Apple Music sign-in sheet using an isolated, non-persistent WKWebView.
/// Captures the `media-user-token` cookie automatically once sign-in finishes and immediately
/// clears the temporary web session data. Never reads Safari or Chrome cookies.
struct AppleMusicSignInSheet: View {
    let onTokenCaptured: (String) -> Void
    let onCancel: () -> Void
    @ObservedObject private var l10n = Localization.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("library.appleMusic.webSheetTitle"))
                        .font(.headline)
                    Text(L10n.string("library.appleMusic.webSheetHint"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.string("library.appleMusic.webSheetCancel"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            AppleMusicWebView(onTokenCaptured: onTokenCaptured)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 520, height: 640)
        .environment(\.locale, l10n.locale)
    }
}

private struct AppleMusicWebView: NSViewRepresentable {
    let onTokenCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTokenCaptured: onTokenCaptured)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.startPolling(webView: webView)
        if let loginURL = URL(string: "https://music.apple.com/login") {
            webView.load(URLRequest(url: loginURL))
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        nsView.stopLoading()
        nsView.navigationDelegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let onTokenCaptured: (String) -> Void
        private var didCapture = false
        private var pollTask: Task<Void, Never>?

        init(onTokenCaptured: @escaping (String) -> Void) {
            self.onTokenCaptured = onTokenCaptured
        }

        func startPolling(webView: WKWebView) {
            pollTask?.cancel()
            pollTask = Task { [weak self, weak webView] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self, let webView, !self.didCapture else { break }
                    self.checkCookies(in: webView)
                }
            }
        }

        func stop() {
            pollTask?.cancel()
            pollTask = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkCookies(in: webView)
        }

        private func checkCookies(in webView: WKWebView) {
            guard !didCapture else { return }
            let dataStore = webView.configuration.websiteDataStore
            dataStore.httpCookieStore.getAllCookies { [weak self, weak webView] cookies in
                Task { @MainActor in
                    guard let self, !self.didCapture else { return }
                    guard
                        let match = cookies.first(where: {
                            $0.name.lowercased() == "media-user-token"
                                && $0.domain.lowercased().hasSuffix("apple.com")
                                && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        })
                    else { return }
                    self.didCapture = true
                    self.stop()
                    let captured = match.value
                    webView?.stopLoading()
                    let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
                    Task { @MainActor [weak self] in
                        await dataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast)
                        self?.onTokenCaptured(captured)
                    }
                }
            }
        }
    }
}
