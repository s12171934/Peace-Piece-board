import AppKit
import SwiftUI

// Use the property wrapper when Command Line Tools ships without the @State macro plugin.
private typealias LocalState<Value> = SwiftUI.State<Value>

@main
struct ShellApp: App {
    @StateObject private var store = ShellStore()
    @LocalState private var systemScheme: ColorScheme?

    var body: some Scene {
        Window("Mac Module Shell", id: "main") {
            ShellView()
                .environmentObject(store)
                .preferredColorScheme(store.themeMode.colorScheme ?? systemScheme)
                .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { appearance in
                    systemScheme = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
                }
                .frame(minWidth: 780, minHeight: 540)
        }
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { store.page = .settings }
                    .keyboardShortcut(",")
            }
        }
    }
}

private extension ThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// Choose the higher-contrast text color independently for each editable surface.
private struct Swatch {
    let fill: Color
    let ink: Color

    init(_ hex: String) {
        let rgb = UInt32(hex.dropFirst(), radix: 16) ?? 0
        let r = Double(rgb >> 16) / 255
        let g = Double((rgb >> 8) & 255) / 255
        let b = Double(rgb & 255) / 255
        fill = Color(.sRGB, red: r, green: g, blue: b)
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        ink = luminance > 0.179 ? .black : .white
    }

    static func hex(for color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int((min(1, max(0, $0)) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}

private struct ShellColors {
    let background: Swatch
    let panel: Swatch
    let accent: Swatch

    init(_ palette: ThemePalette) {
        background = Swatch(palette.hex(for: .dominant))
        panel = Swatch(palette.hex(for: .secondary))
        accent = Swatch(palette.hex(for: .accent))
    }
}

private extension View {
    func panel(_ colors: ShellColors) -> some View {
        padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(colors.panel.ink)
            .background(colors.panel.fill, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(colors.panel.ink.opacity(0.09))
            }
    }
}

private struct ActionStyle: ButtonStyle {
    let swatch: Swatch

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .fixedSize()
            .padding(.horizontal, 15)
            .frame(minWidth: 68, minHeight: 31)
            .foregroundStyle(swatch.ink)
            .background(swatch.fill, in: Capsule())
            .overlay {
                Capsule().fill(swatch.ink.opacity(configuration.isPressed ? 0.15 : 0))
            }
            .overlay { Capsule().strokeBorder(swatch.ink.opacity(0.17)) }
            .contentShape(Capsule())
    }
}

private struct ShellView: View {
    @EnvironmentObject private var store: ShellStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let variant: PaletteVariant = scheme == .dark ? .dark : .light
        let colors = ShellColors(store.palette(variant))
        HStack(spacing: 0) {
            sidebar(colors)
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(store.page.title).font(.largeTitle.bold())
                    Spacer()
                    if store.page == .settings {
                        Picker("설정 항목", selection: $store.settingsModule) {
                            Text("기본 설정").tag(ShellModule?.none)
                            ForEach(store.installedModules) { module in
                                Text(module.title).tag(Optional(module))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .environment(\.colorScheme, colors.background.ink == .black ? .light : .dark)
                        .fixedSize()
                    }
                }
                .padding(.horizontal, 30)
                .padding(.top, 24)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch store.page {
                        case .home: installedList(colors)
                        case .marketplace: marketplace(colors)
                        case .scenes: SceneEditor(colors: colors)
                        case .settings: ShellSettings(variant: variant, colors: colors)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 28)
                }
                .id(store.page)
            }
            .foregroundStyle(colors.background.ink)
            .background(colors.background.fill)
        }
        .toolbar {
            if store.moduleState(.dictation) == .active {
                DictationTools(showTimer: store.showRecordingTimer)
            }
        }
    }

    private func sidebar(_ colors: ShellColors) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(store.visibleMenu) { page in
                let selected = page == store.page
                Button {
                    store.page = page
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: page.systemImage).frame(width: 20)
                        Text(page.title)
                    }
                    .font(.system(size: 14, weight: selected ? .semibold : .regular))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .frame(height: 37)
                    .foregroundStyle(selected ? colors.accent.ink : colors.panel.ink)
                    .background(selected ? colors.accent.fill : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 22)
        .frame(width: 196)
        .background(colors.panel.fill)
        .overlay(alignment: .trailing) { colors.panel.ink.opacity(0.1).frame(width: 1) }
    }

    private func installedList(_ colors: ShellColors) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("설치된 모듈").font(.headline)
            if store.installedModules.isEmpty {
                Text("설치된 모듈이 없습니다.").panel(colors)
            }
            ForEach(store.installedModules) { module in
                HStack(spacing: 14) {
                    ModuleInfo(module: module, state: store.moduleState(module), colors: colors)
                    Spacer()
                    if let page = module.menuPage, store.visibleMenu.contains(page) {
                        Button("열기") { store.page = page }
                            .buttonStyle(ActionStyle(swatch: colors.accent))
                    } else {
                        Button("모듈 설정") {
                            store.settingsModule = module
                            store.page = .settings
                        }
                        .buttonStyle(ActionStyle(swatch: colors.background))
                    }
                }
                .panel(colors)
            }
        }
    }

    private func marketplace(_ colors: ShellColors) -> some View {
        ForEach(ShellModule.allCases) { module in
            let state = store.moduleState(module)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ModuleInfo(module: module, state: state, colors: colors)
                    Spacer()
                    if state == .available {
                        Button("설치") { store.install(module) }
                            .buttonStyle(ActionStyle(swatch: colors.accent))
                    } else {
                        Button("삭제") { store.remove(module) }
                            .buttonStyle(ActionStyle(swatch: colors.background))
                            .help("모듈 설정은 다시 설치할 때 복원됩니다.")
                        Button(state == .active ? "비활성화" : "활성화") {
                            store.setActive(module, state != .active)
                        }
                        .buttonStyle(ActionStyle(swatch: state == .active ? colors.background : colors.accent))
                    }
                }
                Text(module.summary)
                Label(
                    module.menuPage == nil ? "활성화하면 도구 막대에서 사용합니다." : "활성화하면 사이드바에 표시됩니다.",
                    systemImage: module.menuPage == nil ? "menubar.rectangle" : "sidebar.left"
                )
                .font(.callout)
            }
            .panel(colors)
        }
    }
}

private struct ModuleInfo: View {
    let module: ShellModule
    let state: ModuleInstallState
    let colors: ShellColors

    var body: some View {
        Image(systemName: module.systemImage)
            .font(.system(size: 19, weight: .medium))
            .frame(width: 42, height: 42)
            .foregroundStyle(colors.accent.ink)
            .background(colors.accent.fill, in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
            Text(module.title).font(.title3.weight(.semibold))
            Text(state.title).font(.callout)
        }
    }
}

private extension PaletteRole {
    var usage: String {
        switch self {
        case .dominant: "본문 배경"
        case .secondary: "사이드바와 설정 카드"
        case .accent: "선택 메뉴와 주요 버튼"
        }
    }
}

private struct PaletteStrip: View {
    let colors: ShellColors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        GeometryReader { proxy in
            HStack(spacing: 0) {
                colors.background.fill.frame(width: proxy.size.width * 0.6)
                colors.panel.fill.frame(width: proxy.size.width * 0.3)
                colors.accent.fill.frame(width: proxy.size.width * 0.1)
            }
        }
        .frame(height: 12)
        .clipShape(shape)
        .overlay { shape.strokeBorder(colors.panel.ink.opacity(0.2)) }
        .accessibilityHidden(true)
    }
}

private struct ShellSettings: View {
    @EnvironmentObject private var store: ShellStore
    @FocusState private var focusedPreset: PalettePreset?
    let variant: PaletteVariant
    let colors: ShellColors

    var body: some View {
        if let module = store.settingsModule {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("\(module.title) 설정", systemImage: module.systemImage).font(.headline)
                    Spacer()
                    Text(store.moduleState(module).title)
                }
                switch module {
                case .scenes:
                    Toggle("초안과 상세 화면의 글자 크게 표시", isOn: $store.largeSceneText)
                    Toggle("글자 수 표시", isOn: $store.showSceneCharacterCount)
                case .dictation:
                    Toggle("녹음 경과 시간 표시", isOn: $store.showRecordingTimer)
                    Text("받아쓰기는 실제 녹음이나 전송 없이 동작하는 시뮬레이션입니다.")
                        .font(.callout)
                }
            }
            .toggleStyle(.switch)
            .tint(colors.accent.fill)
            .panel(colors)
        } else {
            theme
            menuOrder
        }
    }

    private var theme: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("화면 모드").font(.headline)
                Spacer()
                Picker("화면 모드", selection: $store.themeMode) {
                    ForEach(ThemeMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .environment(\.colorScheme, colors.panel.ink == .black ? .light : .dark)
                .frame(width: 222)
            }
            Text(variant == .dark ? "어두운 팔레트" : "밝은 팔레트").font(.headline)
            HStack(spacing: 10) {
                ForEach(PalettePreset.allCases) { preset in
                    presetButton(preset)
                }
            }

            HStack(spacing: 12) {
                ForEach(PaletteRole.allCases) { role in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(role.title).fontWeight(.semibold)
                        Text(role.usage).font(.callout)
                        HStack {
                            ColorPicker(role.title, selection: color(for: role), supportsOpacity: false)
                                .labelsHidden()
                            Text(store.palette(variant).hex(for: role))
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        .padding(.top, 3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .panel(colors)
    }

    private func presetButton(_ preset: PalettePreset) -> some View {
        let palette = preset.palette(for: variant)
        let selected = store.palette(variant).matches(palette)
        let shape = RoundedRectangle(cornerRadius: 9)
        return Button {
            store.setPalette(palette)
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text(preset.title).fontWeight(.medium)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(colors.accent.fill)
                    }
                }
                PaletteStrip(colors: ShellColors(palette))
            }
            .padding(10)
            .foregroundStyle(colors.background.ink)
            .background(colors.background.fill, in: shape)
            .overlay {
                shape.strokeBorder(selected ? colors.accent.fill : colors.background.ink.opacity(0.2),
                                   lineWidth: selected ? 2 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focused($focusedPreset, equals: preset)
        .focusEffectDisabled()
        .overlay {
            if focusedPreset == preset {
                RoundedRectangle(cornerRadius: 12).stroke(colors.panel.ink, lineWidth: 2).padding(-3)
            }
        }
        .accessibilityLabel("\(preset.title) 팔레트")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(preset.title) 팔레트 적용")
    }

    private func color(for role: PaletteRole) -> Binding<Color> {
        Binding {
            Swatch(store.palette(variant).hex(for: role)).fill
        } set: { value in
            if let hex = Swatch.hex(for: value) {
                store.setColor(hex, for: role, in: variant)
            }
        }
    }

    private var menuOrder: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("메뉴 순서").font(.headline).padding(.bottom, 4)
            ForEach(store.visibleMenu) { page in
                HStack(spacing: 10) {
                    Label(page.title, systemImage: page.systemImage)
                    Spacer()
                    moveButton(page, by: -1).disabled(page == store.visibleMenu.first)
                    moveButton(page, by: 1).disabled(page == store.visibleMenu.last)
                }
            }
        }
        .panel(colors)
    }

    private func moveButton(_ page: ShellPage, by offset: Int) -> some View {
        let description = "\(page.title) \(offset < 0 ? "위로" : "아래로") 이동"
        return Button {
            store.moveMenu(page, by: offset)
        } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
                .frame(width: 32, height: 26)
                .background(colors.panel.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description)
        .help(description)
    }
}

private struct SceneEditor: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var detail = false
    let colors: ShellColors

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(detail ? "상세 · 초안 미리보기" : "초안").font(.headline)
                Spacer()
                if store.showSceneCharacterCount {
                    Text("\(store.sceneDraft.count)자").monospacedDigit()
                }
            }
            Group {
                if detail {
                    Text(store.sceneDraft.isEmpty ? "아직 작성한 초안이 없습니다." : store.sceneDraft)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, minHeight: 240, alignment: .topLeading)
                } else {
                    TextEditor(text: $store.sceneDraft)
                        .accessibilityLabel("초안")
                        .scrollContentBackground(.hidden)
                        .frame(height: 240)
                }
            }
            .font(.system(size: store.largeSceneText ? 20 : 16))
            .foregroundStyle(colors.background.ink)
            .tint(colors.background.ink)
            .padding(12)
            .background(colors.background.fill, in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Button("씬 설정") {
                    store.settingsModule = .scenes
                    store.page = .settings
                }
                .buttonStyle(ActionStyle(swatch: colors.background))
                Spacer()
                Button(detail ? "초안 편집" : "상세 보기") { detail.toggle() }
                    .buttonStyle(ActionStyle(swatch: colors.accent))
            }
        }
        .panel(colors)
    }
}

private struct DictationTools: ToolbarContent {
    let showTimer: Bool
    @LocalState private var started: Date?
    @LocalState private var enteringText = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 5) {
                Text(started == nil ? "받아쓰기 · 시뮬레이션" : "녹음 중 · 시뮬레이션")
                if showTimer, let started {
                    Text(started, style: .timer).monospacedDigit()
                }
            }
            .font(.callout)
            .fixedSize()
            .allowsHitTesting(false)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                started = started == nil ? Date() : nil
            } label: {
                Label(started == nil ? "녹음 시작" : "녹음 종료",
                      systemImage: started == nil ? "record.circle" : "stop.circle")
            }
            .labelStyle(.titleAndIcon)
        }
        ToolbarItem(placement: .primaryAction) {
            Button {
                started = nil
                enteringText = true
            } label: {
                Label("텍스트 입력", systemImage: "keyboard")
            }
            .labelStyle(.titleAndIcon)
            .sheet(isPresented: $enteringText) { DictationInput() }
        }
    }
}

private struct DictationInput: View {
    @Environment(\.dismiss) private var dismiss
    @LocalState private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("받아쓰기 · 텍스트 입력").font(.title2.bold())
            TextField("한 줄을 입력하세요.", text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($editing)
            Text("시뮬레이션이므로 입력한 내용은 저장하거나 전송하지 않습니다.")
                .font(.callout)
            HStack {
                Spacer()
                Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("입력 완료") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 424)
        .onAppear { editing = true }
    }
}
