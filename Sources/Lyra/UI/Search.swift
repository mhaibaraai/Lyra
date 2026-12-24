import SwiftUI

@MainActor
final class SearchModel: ObservableObject {
    @Published var title: String
    @Published var artist: String
    @Published var results: [Lyrics] = []
    @Published var selection: Int?
    var query: Task<Void, Never>?
    @Published var busy = false
    @Published var status: StatusMessage?
    init(_ track: TrackInfo) {
        title = track.title
        artist = track.artist
    }
}

struct LyricSearch: View {
    let engine: Engine
    let track: TrackInfo
    @StateObject private var model: SearchModel
    @ObservedObject private var l10n = Localization.shared

    init(engine: Engine, track: TrackInfo) {
        self.engine = engine
        self.track = track
        _model = StateObject(wrappedValue: SearchModel(track))
    }

    private var canSearch: Bool {
        !model.busy && !model.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField(L10n.string("search.titlePlaceholder"), text: $model.title)
                TextField(L10n.string("search.artistPlaceholder"), text: $model.artist)
                Button(L10n.string("search.button"), action: search)
                    .disabled(!canSearch)
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit(search)

            HStack(spacing: 0) {
                List(model.results.indices, id: \.self, selection: $model.selection) { index in
                    let item = model.results[index]
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.localizedSource(item.origin))
                            .font(.headline)
                            .lineLimit(1)
                        Text(badgeSummary(for: item))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let detail = Self.versionDetail(for: item, trackTitle: track.title) {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                    .tag(index)
                }
                .listStyle(.sidebar)
                .frame(width: 214)

                Divider()

                ScrollView {
                    if let i = model.selection, model.results.indices.contains(i) {
                        LazyVStack(alignment: .leading, spacing: 9) {
                            ForEach(model.results[i].lines.indices, id: \.self) { j in
                                let line = model.results[i].lines[j]
                                HStack(alignment: .top, spacing: 10) {
                                    Text(String(format: "%02d:%02d", Int(line.start) / 60, Int(line.start) % 60))
                                        .font(.callout)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(line.text)
                                            .textSelection(.enabled)
                                        if let tr = line.cleanTranslation {
                                            Text(tr)
                                                .font(.callout)
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(14)
                    } else if !model.busy {
                        Text(L10n.string("search.emptyPreview"))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.top, 120)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
            )

            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status?.text ?? "")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.string("search.useAndLock")) { choose() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.selection == nil)
            }
        }
        .padding(18)
        .frame(width: 720, height: 480)
        .environment(\.locale, l10n.locale)
        .onAppear(perform: search)
        .onDisappear { model.query?.cancel() }
    }

    private func badgeSummary(for item: Lyrics) -> String {
        let sync = L10n.string(item.isWordSynced ? "search.badge.word" : "search.badge.line")
        return item.hasTranslation ? L10n.format("search.badge.withTranslation", sync) : sync
    }

    static func queryTrack(from track: TrackInfo, title: String, artist: String) -> (song: TrackInfo, edited: Bool) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let edited = cleanTitle != track.title || cleanArtist != track.artist
        var song = track
        if edited {
            song.spotifyID = nil
            song.album = ""
        }
        song.title = cleanTitle
        song.artist = cleanArtist
        return (song, edited)
    }

    static func versionDetail(for item: Lyrics, trackTitle: String) -> String? {
        let title = item.matchedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let album = item.matchedAlbum?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let titleDiffers = !title.isEmpty && TrackMatch.canonical(title) != TrackMatch.canonical(trackTitle)
        if titleDiffers && !album.isEmpty && TrackMatch.canonical(album) != TrackMatch.canonical(title) {
            return "\(title) · \(album)"
        }
        if titleDiffers { return title }
        if !album.isEmpty { return album }
        return nil
    }

    private func search() {
        let (song, edited) = Self.queryTrack(from: track, title: model.title, artist: model.artist)
        guard !model.busy, !song.title.isEmpty else { return }
        model.query?.cancel()
        model.selection = nil
        model.results = []
        model.busy = true
        model.status = .key("search.status.searching")
        model.query = engine.search(song, relaxed: edited) { result in
            model.busy = false
            switch result {
            case .success(let matches):
                model.results = matches
                model.selection = matches.indices.first
                if matches.isEmpty {
                    model.status = .key("search.status.empty")
                } else {
                    model.status = .found(song.title, matches.count)
                }
            case .failure(let error):
                model.status = .key(
                    isCancellationError(error) ? "search.status.stopped" : "search.status.failed")
            }
        }
    }

    private func choose() {
        guard let i = model.selection, model.results.indices.contains(i) else { return }
        model.query?.cancel()
        model.busy = true
        model.query = Task {
            defer { model.busy = false }
            do {
                try await engine.select(model.results[i], for: track)
                model.status = .locked(model.results[i].origin)
            } catch Engine.SelectionError.trackChanged {
                model.status = .key("search.status.trackChanged")
            } catch Engine.SelectionError.busy {
                model.status = .key("search.status.busy")
            } catch {
                if !isCancellationError(error) { model.status = .key("search.status.saveFailed") }
            }
        }
    }
}
