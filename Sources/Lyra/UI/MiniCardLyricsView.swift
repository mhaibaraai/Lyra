import AppKit
import QuartzCore
import SwiftUI

struct MiniCardLyricsView: View {
    @ObservedObject var model: MiniCardModel
    @ObservedObject private var l10n = Localization.shared
    let panelWidth: CGFloat
    let onSeek: (TimeInterval) -> Void
    let onSearch: () -> Void
    let onImport: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var prefersDarkText: Bool { colorScheme != .dark }

    private var primaryColor: Color {
        prefersDarkText ? Color.black.opacity(0.90) : Color.white.opacity(0.96)
    }

    private var pendingColor: Color {
        prefersDarkText ? Color.black.opacity(0.34) : Color.white.opacity(0.42)
    }

    private var inactiveColor: Color {
        prefersDarkText ? Color.black.opacity(0.36) : Color.white.opacity(0.40)
    }

    private var translationColor: Color {
        prefersDarkText ? Color.black.opacity(0.66) : Color.white.opacity(0.76)
    }

    private var inactiveTranslationColor: Color {
        prefersDarkText ? Color.black.opacity(0.28) : Color.white.opacity(0.30)
    }

    private var tintColor: Color {
        let p = model.palette
        return Color(red: p.red, green: p.green, blue: p.blue)
    }

    private var mainFontSize: CGFloat {
        min(max(16.5, panelWidth * 0.052), 19.5)
    }

    private var translationFontSize: CGFloat {
        max(12, mainFontSize * 0.72)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if model.track == nil {
                let waiting = L10n.string("status.waiting")
                let idleSubtitle =
                    (model.lyricsStatus.isEmpty || model.lyricsStatus == waiting)
                    ? L10n.string("miniCard.waitingLyricsSubtitle")
                    : model.lyricsStatus
                emptyState(
                    title: L10n.string("miniCard.waitingTitle"),
                    subtitle: idleSubtitle,
                    showActions: false
                )
            } else if model.lines.isEmpty {
                emptyState(
                    title: model.lyricsStatus.isEmpty ? L10n.string("miniCard.noSyncedLyrics") : model.lyricsStatus,
                    subtitle: nil,
                    showActions: true
                )
            } else {
                lyricsScrollView
            }

            if !model.lines.isEmpty, !model.shouldAutoScroll(), model.activeIndex != nil {
                Button {
                    model.resumeAutoScroll()
                } label: {
                    Label(L10n.string("miniCard.returnToCurrent"), systemImage: "arrow.uturn.left")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(prefersDarkText ? Color.black.opacity(0.84) : Color.white.opacity(0.92))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(
                                (prefersDarkText ? Color.black : Color.white).opacity(0.14), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .padding(12)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { backdropLayer }
        .clipped()
    }

    private var backdropLayer: some View {
        GeometryReader { bg in
            ZStack {
                BehindWindowGlassView(material: prefersDarkText ? .popover : .hudWindow)
                if let artwork = model.artwork {
                    Image(decorative: artwork.cgImage, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .frame(width: bg.size.width, height: bg.size.height)
                        .scaleEffect(1.35)
                        .blur(radius: 44)
                        .saturation(prefersDarkText ? 0.75 : 1.05)
                        .opacity(prefersDarkText ? 0.16 : 0.24)
                        .clipped()
                } else {
                    tintColor.opacity(prefersDarkText ? 0.10 : 0.22)
                }
                LinearGradient(
                    colors: prefersDarkText
                        ? [Color.white.opacity(0.30), Color.white.opacity(0.18)]
                        : [Color.black.opacity(0.18), Color.black.opacity(0.32)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: bg.size.width, height: bg.size.height)
            .clipped()
        }
        .allowsHitTesting(false)
    }

    private var lyricsScrollView: some View {
        GeometryReader { scrollGeo in
            let topPad = max(20, floor(scrollGeo.size.height * 0.16))
            let bottomPad = max(32, floor(scrollGeo.size.height * 0.38))
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(model.lines.enumerated()), id: \.offset) { idx, line in
                            lyricRow(index: idx, line: line)
                                .id(idx)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, topPad)
                    .padding(.bottom, bottomPad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 2).onChanged { _ in
                        model.noteManualScroll()
                    }
                )
                .background(ScrollWheelDetector { model.noteManualScroll() })
                .mask(verticalFadeMask)
                .onChange(of: model.activeIndex) { _, newIndex in
                    scrollToActive(newIndex, proxy: proxy, animated: !reduceMotion)
                }
                .onChange(of: model.manualScrollAt) { _, newValue in
                    if newValue == nil {
                        scrollToActive(model.activeIndex, proxy: proxy, animated: !reduceMotion)
                    }
                }
                .onAppear {
                    scrollToActive(model.activeIndex, proxy: proxy, animated: false)
                }
            }
        }
    }

    @ViewBuilder
    private func lyricRow(index: Int, line: Line) -> some View {
        let isActive = index == model.activeIndex
        let isHovered = model.hoveredLineIndex == index
        let text = model.displayText(line.text)
        let translation = model.showTranslation ? line.cleanTranslation.map { model.displayText($0) } : nil

        Button {
            model.resumeAutoScroll()
            onSeek(model.seekPosition(forLyric: line.start))
        } label: {
            VStack(alignment: .leading, spacing: 2.5) {
                if isActive && model.karaoke && model.isWordSynced && !reduceMotion {
                    if model.isVisible && model.status == .playing {
                        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { _ in
                            let progress = MiniCardLogic.wordProgress(for: line, at: model.lyricPosition())
                            karaokeText(text, progress: progress)
                        }
                    } else {
                        karaokeText(text, progress: MiniCardLogic.wordProgress(for: line, at: model.lyricPosition()))
                    }
                } else {
                    Text(text)
                        .font(.system(size: isActive ? mainFontSize : mainFontSize * 0.94, weight: .bold))
                        .lineSpacing(1.5)
                        .foregroundStyle(isActive ? primaryColor : inactiveColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let translation {
                    Text(translation)
                        .font(.system(size: translationFontSize, weight: .medium))
                        .lineSpacing(1.5)
                        .foregroundStyle(isActive ? translationColor : inactiveTranslationColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isHovered
                            ? (prefersDarkText ? Color.black.opacity(0.06) : Color.white.opacity(0.09))
                            : Color.clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            model.hoveredLineIndex = inside ? index : (model.hoveredLineIndex == index ? nil : model.hoveredLineIndex)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isActive)
    }

    private func karaokeText(_ text: String, progress: Double) -> some View {
        let clamped = min(max(progress, 0), 1)
        let chars = Array(text)
        let split = Int((Double(chars.count) * clamped).rounded(.toNearestOrAwayFromZero))
        let sungPart = String(chars.prefix(split))
        let restPart = String(chars.dropFirst(split))
        return (Text(sungPart).foregroundStyle(primaryColor) + Text(restPart).foregroundStyle(pendingColor))
            .font(.system(size: mainFontSize, weight: .bold))
            .lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var verticalFadeMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.10),
                .init(color: .black, location: 0.84),
                .init(color: .clear, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func emptyState(title: String, subtitle: String?, showActions: Bool) -> some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryColor.opacity(0.85))
                .multilineTextAlignment(.center)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(translationColor)
                    .multilineTextAlignment(.center)
            }
            if showActions {
                HStack(spacing: 8) {
                    Button(L10n.string("miniCard.searchLyrics"), action: onSearch)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(L10n.string("miniCard.importLocal"), action: onImport)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func scrollToActive(_ index: Int?, proxy: ScrollViewProxy, animated: Bool) {
        guard let index, model.lines.indices.contains(index), model.shouldAutoScroll() else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.28)) {
                proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.34))
            }
        } else {
            proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.34))
        }
    }
}

private struct BehindWindowGlassView: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.material != material {
            view.material = material
        }
        if view.state != .active {
            view.state = .active
        }
    }
}

/// Detects trackpad/mouse wheel scrolling inside SwiftUI's ScrollView so manual browsing pauses auto-follow.
private struct ScrollWheelDetector: NSViewRepresentable {
    let onScroll: () -> Void

    func makeNSView(context: Context) -> DetectorView {
        let view = DetectorView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: DetectorView, context: Context) {
        nsView.onScroll = onScroll
    }

    final class DetectorView: NSView {
        var onScroll: (() -> Void)?
        private nonisolated(unsafe) var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let win = self.window, event.window === win else { return event }
                let local = self.convert(event.locationInWindow, from: nil)
                if self.bounds.contains(local) {
                    self.onScroll?()
                }
                return event
            }
        }

        private func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
