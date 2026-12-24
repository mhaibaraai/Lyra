import SwiftUI

private struct StyleSample: NSViewRepresentable {
    let style: DesktopStyle
    let lightBackground: Bool

    func makeNSView(context: Context) -> LyricCanvas {
        LyricCanvas(frame: .zero, blendingMode: .withinWindow)
    }

    func updateNSView(_ view: LyricCanvas, context: Context) {
        view.forcedLightAppearance = lightBackground
        let words = Array("风吹过夏夜").enumerated().map { i, char in
            Word(start: Double(i), end: Double(i + 1), text: String(char))
        }
        let sample = Line(start: 0, end: 5, words: words, translation: "A summer breeze")
        let next = Line(start: 5, end: 10, words: [Word(start: 5, end: 10, text: "星光落在窗前")])
        view.renderSample = { [weak view] in
            view?.draw(sample, next: next, elapsed: 2.6, style: style)
            view?.main.preview(vertical: style.vertical)
        }
        view.renderSample?()
    }
}

struct AppearanceSettings: View {
    @ObservedObject var model: DesktopModel
    @ObservedObject private var l10n = Localization.shared
    private let fonts = NSFontManager.shared.availableFontFamilies.sorted()

    var body: some View {
        HStack(spacing: 0) {
            previewPane
                .padding(.leading, 18)
                .padding(.vertical, 18)
            Form {
                Section(L10n.string("appearance.section.layout")) {
                    Picker(L10n.string("appearance.orientation"), selection: $model.style.vertical) {
                        Text(L10n.string("appearance.horizontal")).tag(false)
                        Text(L10n.string("appearance.vertical")).tag(true)
                    }.pickerStyle(.segmented)
                    Picker(L10n.string("appearance.secondLine"), selection: $model.style.rows) {
                        ForEach(DesktopStyle.Rows.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                    }.pickerStyle(.segmented)
                    Picker(L10n.string("appearance.alignment"), selection: $model.style.align) {
                        Text(L10n.string(model.style.vertical ? "appearance.align.top" : "appearance.align.left")).tag(
                            0)
                        Text(L10n.string("appearance.align.center")).tag(1)
                        Text(L10n.string(model.style.vertical ? "appearance.align.bottom" : "appearance.align.right"))
                            .tag(2)
                    }.pickerStyle(.segmented)
                    slider(
                        L10n.string(model.style.vertical ? "appearance.maxHeight" : "appearance.maxWidth"),
                        $model.style.maxSpanRatio,
                        0.30...0.90,
                        step: 0.05
                    )
                    Picker(L10n.string("appearance.script"), selection: $model.style.script) {
                        ForEach(DesktopStyle.Script.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                    }.pickerStyle(.segmented)
                }

                Section(L10n.string("appearance.section.style")) {
                    Picker(L10n.string("appearance.backdrop"), selection: $model.style.backdrop) {
                        ForEach(DesktopStyle.Backdrop.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                    }.pickerStyle(.segmented)
                    if model.style.backdrop == .none {
                        Picker(L10n.string("appearance.textShadow"), selection: $model.style.textShadow) {
                            ForEach(DesktopStyle.TextShadow.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Picker(L10n.string("appearance.font"), selection: $model.style.fontName) {
                        Text(L10n.string("appearance.systemFont")).tag("")
                        ForEach(fonts, id: \.self) { Text($0).tag($0) }
                    }
                    Picker(L10n.string("appearance.weight"), selection: $model.style.weight) {
                        Text(L10n.string("appearance.weight.regular")).tag(5)
                        Text(L10n.string("appearance.weight.semibold")).tag(6)
                        Text(L10n.string("appearance.weight.bold")).tag(9)
                    }.pickerStyle(.segmented)
                    slider(L10n.string("appearance.fontSize"), $model.style.size, 14...56)
                    slider(L10n.string("appearance.lineSpacing"), $model.style.spacing, 0...28)
                    slider(L10n.string("appearance.opacity"), $model.style.opacity, 0.3...1, step: 0.05)
                }

                Section(L10n.string("appearance.section.colors")) {
                    LabeledContent(L10n.string("appearance.theme")) {
                        HStack(spacing: 8) {
                            ForEach(LyricPalette.all) { palette in
                                paletteDot(palette)
                            }
                            Text(model.style.matchedPaletteName)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(minWidth: 88, alignment: .trailing)
                        }
                    }
                    DisclosureGroup(L10n.string("appearance.customColors"), isExpanded: $model.showCustomColors) {
                        ColorPicker(L10n.string("appearance.color.sung"), selection: $model.style.sung.color)
                        ColorPicker(L10n.string("appearance.color.pending"), selection: $model.style.pending.color)
                        ColorPicker(L10n.string("appearance.color.subtitle"), selection: $model.style.subtitle.color)
                    }
                }

                Section {
                    Button(L10n.string("appearance.reset")) { model.style.resetAppearance() }
                        .disabled(model.style.isDefaultAppearance)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 780, height: 540)
        .environment(\.locale, l10n.locale)
    }

    private var previewPane: some View {
        ZStack(alignment: .topTrailing) {
            previewBackdrop
            StyleSample(style: model.style, lightBackground: model.lightPreview)
            Button {
                model.lightPreview.toggle()
            } label: {
                Image(systemName: model.lightPreview ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.lightPreview ? Color.black.opacity(0.65) : Color.white.opacity(0.85))
                    .frame(width: 26, height: 26)
                    .background(
                        Circle().fill(model.lightPreview ? Color.black.opacity(0.08) : Color.white.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.string(model.lightPreview ? "appearance.preview.switchDark" : "appearance.preview.switchLight"))
            .padding(10)
        }
        .frame(width: 268)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var previewBackdrop: some View {
        if model.lightPreview {
            ZStack {
                Color(red: 0.96, green: 0.97, blue: 0.98)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(0..<8, id: \.self) { row in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.black.opacity(row % 3 == 0 ? 0.14 : 0.08))
                            .frame(width: row % 2 == 0 ? 190 : 145, height: 10)
                    }
                }
                .padding(24)
            }
        } else {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.13, blue: 0.13),
                    Color(red: 0.09, green: 0.18, blue: 0.16),
                    Color(red: 0.05, green: 0.10, blue: 0.11),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func paletteDot(_ palette: LyricPalette) -> some View {
        let active = model.style.matchedPaletteID == palette.id
        let fillColor = palette.id == "frost-white" ? Color(white: 0.92) : palette.sung.color
        return Button {
            model.style.apply(palette)
        } label: {
            ZStack {
                Circle()
                    .fill(fillColor)
                    .frame(width: 18, height: 18)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75))
                if active {
                    Circle()
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .frame(width: 24, height: 24)
                }
            }
            .frame(width: 24, height: 24)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(palette.name)
        .accessibilityLabel(palette.name)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1)
        -> some View
    {
        HStack {
            Text(title).frame(width: 88, alignment: .leading)
            Slider(value: value, in: range, step: step).labelsHidden().accessibilityLabel(title)
            Text(step == 1 ? "\(Int(value.wrappedValue))" : "\(Int((value.wrappedValue * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

struct GeneralSettings: View {
    let overlay: OverlayController
    @ObservedObject var miniCard: MiniCardController
    @ObservedObject var output: OutputMonitor
    @ObservedObject var model: DesktopModel
    @ObservedObject private var l10n = Localization.shared

    var body: some View {
        Form {
            Section {
                Picker(L10n.string("language.label"), selection: $l10n.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                Toggle(
                    L10n.string("general.showMiniCard"),
                    isOn: Binding(
                        get: { miniCard.isOpen },
                        set: { show in
                            if show { miniCard.show() } else { miniCard.close() }
                        }
                    )
                )
                Toggle(L10n.string("general.karaoke"), isOn: $model.style.karaoke)
                Toggle(L10n.string("general.announce"), isOn: $model.style.announce)
                Toggle(L10n.string("general.hideFullScreen"), isOn: $model.style.hideFullScreen)
                Toggle(L10n.string("general.hideOnCapture"), isOn: $model.style.hideOnCapture)
                Toggle(L10n.string("general.showMenuBarIcon"), isOn: $model.style.showMenuBarIcon)
                Picker(L10n.string("general.hoverAction"), selection: $model.style.hoverAction) {
                    ForEach(DesktopStyle.HoverAction.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(!model.style.showMenuBarIcon)
            } header: {
                Text(L10n.string("general.section.display"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if l10n.needsRelaunchForSystemUI {
                        Text(L10n.string("language.relaunchNote"))
                    }
                    if !model.style.showMenuBarIcon {
                        Text(L10n.string("general.footer.hiddenMenuBar"))
                    } else if !model.style.locked && model.style.hoverAction == .fade {
                        Text(L10n.string("general.footer.fadeRequiresLock"))
                    }
                }
            }

            Section(L10n.string("general.section.position")) {
                Picker(
                    L10n.string("general.display"),
                    selection: Binding(
                        get: { overlay.targetScreen?.displayKey ?? "" },
                        set: { id in
                            if let screen = NSScreen.screens.first(where: { $0.displayKey == id }) {
                                overlay.select(screen)
                                model.objectWillChange.send()
                            }
                        })
                ) {
                    ForEach(Array(NSScreen.screens.enumerated()), id: \.element.displayKey) { index, screen in
                        Text("\(index + 1) · \(screen.localizedName)").tag(screen.displayKey)
                    }
                }
                Toggle(L10n.string("general.lockPosition"), isOn: $model.style.locked)
                Button(L10n.string("general.resetPosition")) { overlay.resetPosition() }
            }

            Section {
                LabeledContent(L10n.string("general.outputDevice"), value: output.name)
                Toggle(L10n.string("general.autoCompensate"), isOn: $output.automatic)
                Stepper(value: $output.adjustment, in: -500...500, step: 10) {
                    LabeledContent(
                        L10n.string("general.manualAdjustment"), value: String(format: "%+d ms", output.adjustment))
                }
                LabeledContent(
                    L10n.string("general.totalCompensation"),
                    value: String(format: "%+d ms", Int((output.delay * 1000).rounded())))
                Button(L10n.string("general.resetAdjustment")) { output.adjustment = 0 }.disabled(
                    output.adjustment == 0)
            } header: {
                Text(L10n.string("general.section.audioSync"))
            } footer: {
                Text(L10n.string("general.footer.audioSync"))
            }.disabled(!output.available)

            UpdateSettings()

            Section {
                Button(L10n.string("general.reset")) { model.style.resetGeneral() }
                    .disabled(model.style.isDefaultGeneral)
            }
        }
        .formStyle(.grouped)
        .frame(width: 780, height: 540)
        .environment(\.locale, l10n.locale)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
            _ in
            model.objectWillChange.send()
        }
    }
}

struct LibrarySettings: View {
    let engine: Engine
    @ObservedObject var model: DesktopModel
    @ObservedObject private var l10n = Localization.shared

    var body: some View {
        Form {
            Section {
                ForEach(model.order, id: \.self) { source in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.displayName)
                            Text(sourceSubtitle(for: source))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle(
                            "",
                            isOn: Binding(
                                get: { model.enabled.contains(source) },
                                set: { on in
                                    if on { model.enabled.insert(source) } else { model.enabled.remove(source) }
                                    model.applySources()
                                })
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(source == .appleMusic && model.appleMusicState == .disconnected)
                        .accessibilityLabel(source.displayName)
                    }
                    .contentShape(Rectangle())
                    .draggable(source.rawValue)
                    .dropDestination(for: String.self) { items, _ in
                        guard let draggedID = items.first,
                            let from = model.order.firstIndex(where: { $0.rawValue == draggedID }),
                            let to = model.order.firstIndex(of: source),
                            from != to
                        else { return false }
                        withAnimation(.snappy(duration: 0.18)) {
                            model.order.move(
                                fromOffsets: IndexSet(integer: from),
                                toOffset: to > from ? to + 1 : to
                            )
                        }
                        model.applySources()
                        return true
                    }
                }
            } header: {
                Text(L10n.string("library.section.sources"))
            } footer: {
                Text(L10n.string("library.footer.sources"))
            }

            Section {
                LabeledContent(L10n.string("library.appleMusic.status"), value: appleMusicStatusText)
                HStack(spacing: 10) {
                    Button(
                        L10n.string(
                            model.appleMusicState == .disconnected
                                ? "library.appleMusic.signIn" : "library.appleMusic.reSignIn")
                    ) {
                        model.appleMusicNotice = nil
                        model.showAppleMusicSignIn = true
                    }
                    .disabled(model.appleMusicBusy)

                    if model.appleMusicState != .disconnected {
                        Button(L10n.string("library.appleMusic.disconnect"), role: .destructive) {
                            disconnectAppleMusic()
                        }
                        .disabled(model.appleMusicBusy)
                    }

                    if model.appleMusicBusy {
                        ProgressView().controlSize(.small)
                    }
                }
                DisclosureGroup(
                    L10n.string("library.appleMusic.manualDisclosure"), isExpanded: $model.showManualAppleMusicToken
                ) {
                    HStack(spacing: 8) {
                        SecureField(
                            L10n.string("library.appleMusic.tokenPlaceholder"), text: $model.manualAppleMusicToken
                        )
                        .textFieldStyle(.roundedBorder)
                        Button(L10n.string("library.appleMusic.connectButton")) {
                            connectAppleMusic(token: model.manualAppleMusicToken)
                        }
                        .disabled(
                            model.appleMusicBusy
                                || model.manualAppleMusicToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.top, 4)
                }
                if let appleMusicNotice = model.appleMusicNotice {
                    Text(appleMusicNotice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.string("library.appleMusic.section"))
            } footer: {
                Text(L10n.string("library.appleMusic.footer"))
            }

            Section {
                Button(L10n.string("library.reset")) { model.resetSources() }
                    .disabled(model.isDefaultSources)
            }

            Section(L10n.string("library.section.cache")) {
                LabeledContent(
                    L10n.string("library.cached"), value: L10n.count("library.trackCount", model.report.count))
                LabeledContent(
                    L10n.string("library.diskUsage"),
                    value: ByteCountFormatStyle(style: .file).locale(l10n.locale).format(model.report.bytes))
                Button(L10n.string("library.clearCache")) { model.confirm = true }
                    .disabled(model.report.count == 0 || model.busy)
            }

            Section(L10n.string("library.section.missing")) {
                LabeledContent(
                    L10n.string("library.pending"), value: L10n.count("library.trackCount", model.report.missing))
                Button(L10n.string(model.busy ? "library.stop" : "library.retryMissing")) {
                    if model.busy { model.operation?.cancel() } else { run(clear: false) }
                }.disabled(!model.busy && (model.report.missing == 0 || model.enabled.isEmpty))
                if let message = model.message { Text(message.text).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 780, height: 540)
        .environment(\.locale, l10n.locale)
        .task {
            await update()
            model.appleMusicState = await AppleMusicSession.shared.state
        }
        .onReceive(NotificationCenter.default.publisher(for: .lyraAppleMusicSessionDidChange)) { _ in
            Task { model.appleMusicState = await AppleMusicSession.shared.state }
        }
        .onDisappear { model.operation?.cancel() }
        .sheet(isPresented: $model.showAppleMusicSignIn) {
            AppleMusicSignInSheet(
                onTokenCaptured: { token in
                    model.showAppleMusicSignIn = false
                    connectAppleMusic(token: token)
                },
                onCancel: { model.showAppleMusicSignIn = false }
            )
        }
        .alert(L10n.string("library.alert.clearTitle"), isPresented: $model.confirm) {
            Button(L10n.string("library.alert.cancel"), role: .cancel) {}
            Button(L10n.string("library.alert.clearConfirm"), role: .destructive) { run(clear: true) }
        } message: {
            Text(L10n.string("library.alert.clearMessage"))
        }
    }

    private var appleMusicStatusText: String {
        switch model.appleMusicState {
        case .disconnected:
            return L10n.string("library.appleMusic.status.disconnected")
        case .connected(let sf):
            return L10n.format("library.appleMusic.status.connected", sf.uppercased())
        case .expired:
            return L10n.string("library.appleMusic.status.expired")
        }
    }

    private func sourceSubtitle(for source: LibrarySource) -> String {
        if source == .appleMusic {
            switch model.appleMusicState {
            case .connected(let sf):
                return "\(source.capability) · \(sf.uppercased()) · \(source.domain)"
            case .expired:
                return "\(L10n.string("library.appleMusic.status.expired")) · \(source.domain)"
            case .disconnected:
                return "\(source.capability) · \(source.domain)"
            }
        }
        return "\(source.capability) · \(source.domain)"
    }

    private func connectAppleMusic(token: String) {
        model.appleMusicBusy = true
        model.appleMusicNotice = L10n.string("library.appleMusic.connecting")
        Task {
            defer { model.appleMusicBusy = false }
            do {
                let sf = try await AppleMusicSession.shared.connect(userToken: token)
                model.manualAppleMusicToken = ""
                model.showManualAppleMusicToken = false
                model.appleMusicState = .connected(storefront: sf)
                model.enabled.insert(.appleMusic)
                model.applySources()
                model.appleMusicNotice = L10n.format("library.appleMusic.connectedNotice", sf.uppercased())
            } catch let error as AppleMusicAuthError where error == .invalidToken || error == .unauthorized {
                model.appleMusicState = await AppleMusicSession.shared.state
                model.appleMusicNotice = L10n.string("library.appleMusic.invalidToken")
            } catch {
                model.appleMusicState = await AppleMusicSession.shared.state
                model.appleMusicNotice = L10n.string("library.appleMusic.networkFailed")
            }
        }
    }

    private func disconnectAppleMusic() {
        model.appleMusicBusy = true
        model.appleMusicNotice = nil
        Task {
            defer { model.appleMusicBusy = false }
            await AppleMusicSession.shared.disconnect()
            model.appleMusicState = .disconnected
            model.enabled.remove(.appleMusic)
            model.applySources()
        }
    }

    private func update() async {
        do { model.report = try await engine.store.summary() } catch {
            model.message = .key("library.status.loadFailed")
        }
    }

    private func run(clear: Bool) {
        model.busy = true
        model.message = .key(clear ? "library.status.clearing" : "library.status.retrying")
        model.operation = Task {
            defer { model.busy = false }
            do {
                if clear {
                    try await engine.store.clearAutomatic()
                    model.message = .key("library.status.cleared")
                } else {
                    let report = try await engine.store.retryMissing()
                    model.message = .matched(report.found, report.failed)
                    engine.loadCached()
                }
            } catch {
                model.message = .key(Task.isCancelled ? "library.status.stopped" : "library.status.failed")
            }
            await update()
        }
    }
}
