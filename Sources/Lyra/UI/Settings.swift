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
    private let fonts = NSFontManager.shared.availableFontFamilies.sorted()

    var body: some View {
        HStack(spacing: 0) {
            previewPane
                .padding(.leading, 18)
                .padding(.vertical, 18)
            Form {
                Section("排版") {
                    Picker("方向", selection: $model.style.vertical) {
                        Text("横排").tag(false)
                        Text("竖排").tag(true)
                    }.pickerStyle(.segmented)
                    Picker("第二行", selection: $model.style.rows) {
                        ForEach(DesktopStyle.Rows.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    Picker("对齐", selection: $model.style.align) {
                        Text(model.style.vertical ? "顶部" : "左侧").tag(0)
                        Text("居中").tag(1)
                        Text(model.style.vertical ? "底部" : "右侧").tag(2)
                    }.pickerStyle(.segmented)
                    slider(
                        model.style.vertical ? "最大高度" : "最大宽度",
                        $model.style.maxSpanRatio,
                        0.30...0.90,
                        step: 0.05
                    )
                    Picker("中文", selection: $model.style.script) {
                        ForEach(DesktopStyle.Script.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                }

                Section("样式") {
                    Picker("背景", selection: $model.style.backdrop) {
                        ForEach(DesktopStyle.Backdrop.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if model.style.backdrop == .none {
                        Picker("文字阴影", selection: $model.style.textShadow) {
                            ForEach(DesktopStyle.TextShadow.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    Picker("字体", selection: $model.style.fontName) {
                        Text("系统字体").tag("")
                        ForEach(fonts, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("字重", selection: $model.style.weight) {
                        Text("常规").tag(5)
                        Text("中粗").tag(6)
                        Text("粗体").tag(9)
                    }.pickerStyle(.segmented)
                    slider("字号", $model.style.size, 14...56)
                    slider("行间距", $model.style.spacing, 0...28)
                    slider("不透明度", $model.style.opacity, 0.3...1, step: 0.05)
                }

                Section("配色") {
                    LabeledContent("主题") {
                        HStack(spacing: 8) {
                            ForEach(LyricPalette.all) { palette in
                                paletteDot(palette)
                            }
                            Text(model.style.matchedPaletteName)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 52, alignment: .trailing)
                        }
                    }
                    DisclosureGroup("自定义颜色", isExpanded: $model.showCustomColors) {
                        ColorPicker("已唱", selection: $model.style.sung.color)
                        ColorPicker("未唱", selection: $model.style.pending.color)
                        ColorPicker("副行与译文", selection: $model.style.subtitle.color)
                    }
                }

                Section {
                    Button("恢复默认外观") { model.style.resetAppearance() }
                        .disabled(model.style.isDefaultAppearance)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 740, height: 520)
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
            .help(model.lightPreview ? "切换为深色背景预览" : "切换为浅色背景预览")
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
            Text(title).frame(width: 62, alignment: .leading)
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
    @ObservedObject var output: OutputMonitor
    @ObservedObject var model: DesktopModel

    var body: some View {
        Form {
            Section {
                Toggle("逐字点亮", isOn: $model.style.karaoke)
                Toggle("切歌时显示歌名和歌手", isOn: $model.style.announce)
                Toggle("全屏时隐藏", isOn: $model.style.hideFullScreen)
                Toggle("截图时隐藏", isOn: $model.style.hideOnCapture)
                Toggle("在菜单栏显示图标", isOn: $model.style.showMenuBarIcon)
                Picker("鼠标移入歌词", selection: $model.style.hoverAction) {
                    ForEach(DesktopStyle.HoverAction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            } header: {
                Text("显示与交互")
            } footer: {
                if !model.style.showMenuBarIcon {
                    Text("隐藏菜单栏图标后，移入歌词可通过控制条打开设置，或在暂停时重新打开 Lyra 进入设置。")
                } else if !model.style.locked && model.style.hoverAction == .fade {
                    Text("未锁定位置时「淡出避让」暂不生效，重新锁定后恢复。")
                }
            }

            Section("位置") {
                Picker(
                    "显示器",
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
                Toggle("锁定位置并允许鼠标穿透", isOn: $model.style.locked)
                Button("恢复当前屏幕默认位置") { overlay.resetPosition() }
            }

            Section {
                LabeledContent("输出设备", value: output.name)
                Toggle("自动补偿设备延迟", isOn: $output.automatic)
                Stepper(value: $output.adjustment, in: -500...500, step: 10) {
                    LabeledContent("手动微调", value: String(format: "%+d ms", output.adjustment))
                }
                LabeledContent("总补偿", value: String(format: "%+d ms", Int((output.delay * 1000).rounded())))
                Button("重置微调") { output.adjustment = 0 }.disabled(output.adjustment == 0)
            } header: {
                Text("音频同步")
            } footer: {
                Text("按输出设备分别保存。正值让歌词延后，负值让歌词提前。")
            }.disabled(!output.available)

            UpdateSettings()

            Section {
                Button("恢复默认通用设置") { model.style.resetGeneral() }
                    .disabled(model.style.isDefaultGeneral)
            }
        }
        .formStyle(.grouped)
        .frame(width: 740, height: 520)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
            _ in
            model.objectWillChange.send()
        }
    }
}

struct LibrarySettings: View {
    let engine: Engine
    @ObservedObject var model: DesktopModel

    var body: some View {
        Form {
            Section {
                ForEach(model.order, id: \.self) { source in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.displayName)
                            Text("\(source.capability) · \(source.domain)")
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
                Text("在线歌词来源")
            } footer: {
                Text("并发查询已开启来源，自动优选逐字进度和外语中文译文，必要时跨源补齐译文；质量相近时按列表顺序优先。手动锁定和内嵌歌词最优先。")
            }

            Section {
                Button("恢复默认曲库设置") { model.resetSources() }
                    .disabled(model.isDefaultSources)
            }

            Section("自动缓存") {
                LabeledContent("已缓存", value: "\(model.report.count) 首")
                LabeledContent(
                    "占用空间", value: ByteCountFormatter.string(fromByteCount: model.report.bytes, countStyle: .file))
                Button("清理自动缓存…") { model.confirm = true }
                    .disabled(model.report.count == 0 || model.busy)
            }

            Section("未匹配歌曲") {
                LabeledContent("待匹配", value: "\(model.report.missing) 首")
                Button(model.busy ? "停止" : "重新匹配缺失歌词") {
                    if model.busy { model.operation?.cancel() } else { run(clear: false) }
                }.disabled(!model.busy && (model.report.missing == 0 || model.enabled.isEmpty))
                if !model.message.isEmpty { Text(model.message).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 740, height: 520)
        .task { await update() }
        .onDisappear { model.operation?.cancel() }
        .alert("清理自动下载的歌词？", isPresented: $model.confirm) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) { run(clear: true) }
        } message: {
            Text("已锁定和导入的歌词、时间偏移都会保留。")
        }
    }

    private func update() async {
        do { model.report = try await engine.store.summary() } catch { model.message = "无法读取歌词缓存。" }
    }

    private func run(clear: Bool) {
        model.busy = true
        model.message = clear ? "正在清理…" : "正在查询已开启的歌词来源…"
        model.operation = Task {
            defer { model.busy = false }
            do {
                if clear {
                    try await engine.store.clearAutomatic()
                    model.message = "已清理自动缓存"
                } else {
                    let report = try await engine.store.retryMissing()
                    model.message = "已匹配 \(report.found) 首"
                    if report.failed > 0 { model.message += "，\(report.failed) 首失败，请重试。" }
                    engine.loadCached()
                }
            } catch { model.message = Task.isCancelled ? "已停止" : "操作失败，请重试。" }
            await update()
        }
    }
}
