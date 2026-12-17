import SwiftUI

@MainActor
final class SearchModel: ObservableObject {
    @Published var title: String
    @Published var artist: String
    @Published var results: [Lyrics] = []
    @Published var selection: Int?
    var query: Task<Void, Never>?
    @Published var busy = false
    @Published var status = ""
    init(_ track: TrackInfo) {
        title = track.title
        artist = track.artist
    }
}

struct LyricSearch: View {
    let engine: Engine
    let track: TrackInfo
    @StateObject private var model: SearchModel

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
                TextField("歌名", text: $model.title)
                TextField("歌手", text: $model.artist)
                Button("搜索", action: search)
                    .disabled(!canSearch)
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit(search)

            HStack(spacing: 0) {
                List(model.results.indices, id: \.self, selection: $model.selection) { index in
                    let item = model.results[index]
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.source)
                            .font(.headline)
                            .lineLimit(1)
                        Text(badgeSummary(for: item))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let detail = versionDetail(for: item) {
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
                        Text("暂无可预览的歌词")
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
                Text(model.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("使用并锁定") { choose() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.busy || model.selection == nil)
            }
        }
        .padding(18)
        .frame(width: 720, height: 480)
        .onAppear(perform: search)
        .onDisappear { model.query?.cancel() }
    }

    private func badgeSummary(for item: Lyrics) -> String {
        let sync = item.isWordSynced ? "逐字同步" : "逐行同步"
        return item.hasTranslation ? "\(sync) · 含译文" : sync
    }

    private func versionDetail(for item: Lyrics) -> String? {
        let album = item.matchedAlbum?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = item.matchedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !album.isEmpty { return album }
        if !title.isEmpty, TrackMatch.canonical(title) != TrackMatch.canonical(track.title) { return title }
        return nil
    }

    private func search() {
        let title = model.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = model.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.busy, !title.isEmpty else { return }
        var song = track
        if title != track.title || artist != track.artist { song.spotifyID = nil }
        song.title = title
        song.artist = artist
        model.query?.cancel()
        model.selection = nil
        model.results = []
        model.busy = true
        model.status = "正在并发查询已开启的来源…"
        model.query = engine.search(song) { result in
            model.busy = false
            switch result {
            case .success(let matches):
                model.results = matches
                model.selection = matches.indices.first
                model.status =
                    matches.isEmpty
                    ? "未找到匹配歌词，请检查来源或调整歌名和歌手。"
                    : "为《\(song.title)》找到 \(matches.count) 份候选歌词"
            case .failure(let error):
                model.status = isCancellationError(error) ? "搜索已停止。" : "搜索失败，请检查网络和歌词来源。"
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
                model.status = "已锁定 \(model.results[i].source)"
            } catch Engine.SelectionError.trackChanged {
                model.status = "歌曲已切换，请重新打开搜索。"
            } catch Engine.SelectionError.busy {
                model.status = "正在保存歌词，请稍后重试。"
            } catch {
                if !isCancellationError(error) { model.status = "保存失败，请重试。" }
            }
        }
    }
}
