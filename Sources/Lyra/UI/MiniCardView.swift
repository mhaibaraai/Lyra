import AppKit
import QuartzCore
import SwiftUI

struct MiniCardActions {
    let onTogglePlayPause: () -> Void
    let onPreviousTrack: () -> Void
    let onNextTrack: () -> Void
    let onSeek: (TimeInterval) -> Void
    let onToggleLyrics: () -> Void
    let onTogglePin: () -> Void
    let onSearch: () -> Void
    let onImport: () -> Void
    let onShowMoreMenu: () -> Void
    let onHoverRegionChange: (CGRect) -> Void
    let onControlsLockChange: (Bool) -> Void
}

@MainActor
final class MiniCardChromeState: ObservableObject {
    @Published var pointerInCover = false
    @Published var isScrubbing = false
    @Published var scrubRatio: Double?
    @Published var controlsVisible = false
}

struct MiniCardView: View {
    @ObservedObject var model: MiniCardModel
    @ObservedObject var chrome: MiniCardChromeState
    @ObservedObject private var l10n = Localization.shared
    let actions: MiniCardActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showControls: Bool {
        chrome.controlsVisible || chrome.isScrubbing || model.track == nil
    }

    var body: some View {
        GeometryReader { geo in
            let layout = MiniCardLayout.resolve(for: geo.size)
            Group {
                switch layout {
                case .coverOnly:
                    coverPanel(size: geo.size, showsLyrics: false)
                        .onAppear { reportCoverRect(CGRect(origin: .zero, size: geo.size)) }
                        .onChange(of: geo.size) { _, newSize in
                            reportCoverRect(CGRect(origin: .zero, size: newSize))
                        }
                case .verticalSplit(let coverSide):
                    VStack(spacing: 0) {
                        let coverSize = CGSize(width: geo.size.width, height: coverSide)
                        coverPanel(size: coverSize, showsLyrics: true)
                            .frame(width: coverSize.width, height: coverSize.height)
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(height: 0.5)
                        MiniCardLyricsView(
                            model: model,
                            panelWidth: geo.size.width,
                            onSeek: actions.onSeek,
                            onSearch: actions.onSearch,
                            onImport: actions.onImport
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .onAppear {
                        // Convert SwiftUI top-origin cover rect to AppKit bottom-origin coordinates.
                        reportCoverRect(
                            CGRect(x: 0, y: geo.size.height - coverSide, width: geo.size.width, height: coverSide))
                    }
                    .onChange(of: geo.size) { _, newSize in
                        let nextLayout = MiniCardLayout.resolve(for: newSize)
                        if case .verticalSplit(let nextSide) = nextLayout {
                            reportCoverRect(
                                CGRect(x: 0, y: newSize.height - nextSide, width: newSize.width, height: nextSide))
                        }
                    }
                case .horizontalSplit(let coverSide):
                    HStack(spacing: 0) {
                        let coverSize = CGSize(width: coverSide, height: geo.size.height)
                        coverPanel(size: coverSize, showsLyrics: true)
                            .frame(width: coverSize.width, height: coverSize.height)
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 0.5)
                        MiniCardLyricsView(
                            model: model,
                            panelWidth: max(180, geo.size.width - coverSide),
                            onSeek: actions.onSeek,
                            onSearch: actions.onSearch,
                            onImport: actions.onImport
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .onAppear {
                        reportCoverRect(CGRect(x: 0, y: 0, width: coverSide, height: geo.size.height))
                    }
                    .onChange(of: geo.size) { _, newSize in
                        let nextLayout = MiniCardLayout.resolve(for: newSize)
                        if case .horizontalSplit(let nextSide) = nextLayout {
                            reportCoverRect(CGRect(x: 0, y: 0, width: nextSide, height: newSize.height))
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .onChange(of: chrome.isScrubbing) { _, scrubbing in
            actions.onControlsLockChange(scrubbing || model.track == nil)
        }
        .onChange(of: model.track == nil) { _, empty in
            actions.onControlsLockChange(chrome.isScrubbing || empty)
        }
        .onAppear {
            actions.onControlsLockChange(chrome.isScrubbing || model.track == nil)
        }
    }

    private func reportCoverRect(_ rect: CGRect) {
        actions.onHoverRegionChange(rect)
    }

    @ViewBuilder
    private func coverPanel(size: CGSize, showsLyrics: Bool) -> some View {
        let compact = min(size.width, size.height) < 255
        ZStack {
            artworkBackground(size: size)

            if showControls {
                progressiveBlurOverlay(size: size)
                    .transition(.opacity)

                VStack(spacing: 0) {
                    topToolbar(showsLyrics: showsLyrics, compact: compact)
                        .padding(.top, 9)
                        .padding(.trailing, compact ? 8 : 10)
                        .padding(.leading, compact ? 68 : 74)

                    Spacer(minLength: 6)

                    bottomControls(compact: compact)
                        .padding(.horizontal, compact ? 12 : 16)
                        .padding(.bottom, compact ? 10 : 14)
                }
                .frame(width: size.width, height: size.height)
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: showControls)
    }

    @ViewBuilder
    private func artworkBackground(size: CGSize) -> some View {
        if let artwork = model.artwork {
            Image(decorative: artwork.cgImage, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .id(model.artworkTrackKey ?? "")
                .transition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.artworkTrackKey)
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.13, green: 0.15, blue: 0.19),
                        Color(red: 0.08, green: 0.09, blue: 0.12),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "music.note")
                    .font(.system(size: min(size.width, size.height) * 0.24, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.18))
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func progressiveBlurOverlay(size: CGSize) -> some View {
        ZStack {
            if let artwork = model.artwork {
                Image(decorative: artwork.cgImage, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 22)
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.34),
                                .init(color: .black.opacity(0.85), location: 0.62),
                                .init(color: .black, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.32), location: 0.0),
                    .init(color: Color.black.opacity(0.06), location: 0.24),
                    .init(color: Color.black.opacity(0.18), location: 0.45),
                    .init(color: Color.black.opacity(0.62), location: 0.72),
                    .init(color: Color.black.opacity(0.82), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }

    private func topToolbar(showsLyrics: Bool, compact: Bool) -> some View {
        HStack {
            Spacer(minLength: 0)
            HStack(spacing: compact ? 2 : 4) {
                toolbarIconButton(
                    symbol: "quote.bubble",
                    tooltip: L10n.string(showsLyrics ? "miniCard.tooltip.hideLyrics" : "miniCard.tooltip.showLyrics"),
                    highlight: showsLyrics ? .accent : .none,
                    compact: compact,
                    action: actions.onToggleLyrics
                )
                toolbarIconButton(
                    symbol: model.pinned ? "pin.fill" : "pin",
                    tooltip: L10n.string(model.pinned ? "miniCard.tooltip.unpin" : "miniCard.tooltip.pin"),
                    highlight: model.pinned ? .subtle : .none,
                    compact: compact,
                    action: actions.onTogglePin
                )
                toolbarIconButton(
                    symbol: "magnifyingglass",
                    tooltip: L10n.string("miniCard.tooltip.search"),
                    disabled: model.track == nil,
                    compact: compact,
                    action: actions.onSearch
                )
                toolbarIconButton(
                    symbol: "ellipsis",
                    tooltip: L10n.string("miniCard.tooltip.more"),
                    compact: compact,
                    action: actions.onShowMoreMenu
                )
            }
            .padding(.horizontal, compact ? 4 : 5)
            .padding(.vertical, 3)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
            .shadow(color: Color.black.opacity(0.22), radius: 6, y: 2)
        }
    }

    private enum ToolbarHighlight { case none, subtle, accent }

    private func toolbarIconButton(
        symbol: String,
        tooltip: String,
        highlight: ToolbarHighlight = .none,
        disabled: Bool = false,
        compact: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let fillColor: Color
        switch highlight {
        case .none: fillColor = .clear
        case .subtle: fillColor = Color.white.opacity(0.22)
        case .accent: fillColor = Color.accentColor
        }
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .foregroundStyle(
                    disabled
                        ? Color.white.opacity(0.32)
                        : (highlight != .none ? Color.white : Color.white.opacity(0.90))
                )
                .frame(width: compact ? 23 : 26, height: compact ? 20 : 22)
                .background(Capsule().fill(fillColor))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(tooltip)
    }

    private func bottomControls(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.track?.title ?? L10n.string("miniCard.waitingTitle"))
                    .font(.system(size: compact ? 13.5 : 15.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)

                Text(subtitleLine)
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.76))
                    .lineLimit(1)
            }

            if model.isVisible && model.status == .playing && chrome.scrubRatio == nil {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    progressSection(elapsed: model.playbackPosition(), duration: model.track?.duration ?? 0)
                }
            } else {
                let duration = model.track?.duration ?? 0
                let elapsed = chrome.scrubRatio.map { $0 * duration } ?? model.playbackPosition()
                progressSection(elapsed: elapsed, duration: duration)
            }

            transportButtons(compact: compact)
        }
    }

    private var subtitleLine: String {
        guard let track = model.track else {
            let waiting = L10n.string("status.waiting")
            if model.lyricsStatus.isEmpty || model.lyricsStatus == waiting {
                return L10n.string("miniCard.waitingSubtitle")
            }
            return model.lyricsStatus
        }
        let parts = [track.artist, track.album].filter { !$0.isEmpty }
        return parts.isEmpty ? L10n.string("miniCard.unknownArtist") : parts.joined(separator: " — ")
    }

    private func progressSection(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        let ratio = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
        return VStack(spacing: 4) {
            GeometryReader { barGeo in
                let width = max(1, barGeo.size.width)
                let height: CGFloat = chrome.isScrubbing ? 6 : 4
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.28))
                        .frame(height: height)
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: width * ratio, height: height)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0 else { return }
                            chrome.isScrubbing = true
                            chrome.scrubRatio = min(max(Double(value.location.x / width), 0), 1)
                        }
                        .onEnded { value in
                            guard duration > 0 else {
                                chrome.isScrubbing = false
                                chrome.scrubRatio = nil
                                return
                            }
                            let finalRatio = min(max(Double(value.location.x / width), 0), 1)
                            chrome.scrubRatio = nil
                            chrome.isScrubbing = false
                            actions.onSeek(finalRatio * duration)
                        }
                )
            }
            .frame(height: 14)

            HStack {
                Text(MiniCardLogic.formatTime(elapsed))
                    .monospacedDigit()
                Spacer(minLength: 4)
                if let badge = sourceBadge {
                    Text(badge)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Text(MiniCardLogic.formatRemaining(elapsed, duration: duration))
                    .monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.68))
        }
    }

    private var sourceBadge: String? {
        guard model.track != nil else { return nil }
        if let source = model.lyricsSource {
            let localized = L10n.localizedSource(source)
            return model.isWordSynced ? L10n.format("miniCard.sourceWordPrefix", localized) : localized
        }
        return nil
    }

    private func transportButtons(compact: Bool) -> some View {
        let enabled = model.track != nil
        return HStack(spacing: compact ? 20 : 28) {
            Spacer(minLength: 0)
            transportButton(
                symbol: "backward.fill", size: compact ? 16 : 19, tooltip: L10n.string("miniCard.tooltip.previous"),
                enabled: enabled
            ) {
                actions.onPreviousTrack()
            }
            transportButton(
                symbol: model.isVisible && model.status == .playing ? "pause.fill" : "play.fill",
                size: compact ? 22 : 26,
                tooltip: L10n.string(
                    model.isVisible && model.status == .playing ? "miniCard.tooltip.pause" : "miniCard.tooltip.play"),
                enabled: enabled
            ) {
                actions.onTogglePlayPause()
            }
            transportButton(
                symbol: "forward.fill", size: compact ? 16 : 19, tooltip: L10n.string("miniCard.tooltip.next"),
                enabled: enabled
            ) {
                actions.onNextTrack()
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 1)
    }

    private func transportButton(
        symbol: String,
        size: CGFloat,
        tooltip: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Color.white.opacity(enabled ? 0.96 : 0.35))
                .frame(width: size + 14, height: size + 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(tooltip)
    }
}
