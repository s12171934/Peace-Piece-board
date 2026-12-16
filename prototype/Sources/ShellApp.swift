import AppKit
import SwiftUI

// Use the property wrapper when Command Line Tools ships without the @State macro plugin.
private typealias LocalState<Value> = SwiftUI.State<Value>

@main
struct ShellApp: App {
    @StateObject private var store = ShellStore()
    @LocalState private var systemScheme: ColorScheme?

    var body: some Scene {
        Window("보드", id: "main") {
            // A fixed floor beside the content, not `.frame(minWidth:)`: that frame would report 780
            // even when an open piece needs more, hiding the piece's minimum from the window.
            ZStack {
                Color.clear.frame(width: 780, height: 540)
                ShellView()
            }
                .environmentObject(store)
                .preferredColorScheme(store.themeMode.colorScheme ?? systemScheme)
                .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { appearance in
                    systemScheme = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
                }
        }
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("설정…") { store.page = .settings }
                    .keyboardShortcut(",")
            }
            CommandGroup(before: .sidebar) {
                Button(store.sidebarCollapsed ? "사이드바 펼치기" : "사이드바 접기") {
                    withAnimation(.easeInOut(duration: 0.2)) { store.sidebarCollapsed.toggle() }
                }
                .keyboardShortcut("s", modifiers: [.control, .command])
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

private struct ShellView: View {
    @EnvironmentObject private var store: ShellStore
    @Environment(\.colorScheme) private var scheme
    @LocalState private var activeRuntime: PieceRuntime?
    @LocalState private var runtimeError: String?

    var body: some View {
        let variant: PaletteVariant = scheme == .dark ? .dark : .light
        let palette = store.palette(variant)
        let colors = ShellColors(palette)
        HStack(spacing: 0) {
            sidebar(colors)
            if let runtime = activeRuntime {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(runtime.title).font(.title2.bold())
                        Spacer()
                        if let piece = store.installedPieces.first(where: { $0.id == runtime.pieceID }) {
                            Button("끄기") {
                                store.setEnabled(false, for: piece)
                                closePiece()
                            }
                        }
                        Button("닫기", action: closePiece)
                    }
                    .padding(16)
                    PieceRuntimeSurface(runtime: runtime, theme: PieceTheme(
                        appearance: variant == .dark ? .dark : .light,
                        background: palette.hex(for: .dominant), secondary: palette.hex(for: .secondary),
                        accent: palette.hex(for: .accent)
                    ))
                        .id(ObjectIdentifier(runtime))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .foregroundStyle(colors.background.ink)
                .background(colors.background.fill)
            } else {
                board(colors, variant: variant)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { store.sidebarCollapsed.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                }
                .help(store.sidebarCollapsed ? "사이드바 펼치기 (⌃⌘S)" : "사이드바 접기 (⌃⌘S)")
                .accessibilityLabel(store.sidebarCollapsed ? "사이드바 펼치기" : "사이드바 접기")
            }
        }
        .toolbarBackground(colors.panel.fill, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .onDisappear(perform: closePiece)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in closePiece() }
        .onChange(of: store.page) { _, _ in closePiece() }
        .task(id: store.automaticPieceUpdates) { await store.runAutomaticPieceUpdates() }
        .alert("피스를 열 수 없습니다", isPresented: Binding(
            get: { runtimeError != nil }, set: { if !$0 { runtimeError = nil } }
        )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(runtimeError ?? "")
        }
    }

    private func board(_ colors: ShellColors, variant: PaletteVariant) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(store.page.title)
                .font(.largeTitle.bold())
                .padding(.horizontal, 30)
                .padding(.top, 24)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch store.page {
                    case .home:
                        if store.installedPieces.isEmpty {
                            Text("설치한 피스가 없습니다.").panel(colors)
                        } else {
                            ForEach(store.installedPieces) { piece in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(piece.revision.manifest.title).font(.headline)
                                            Text("\(piece.revision.manifest.versionLabel) · \(piece.revision.branch) · \(piece.revision.commit.prefix(7))\(piece.runtimeOrigin.map { $0 == .release ? " · 릴리스" : " · 소스 빌드" } ?? "")")
                                                .font(.callout)
                                        }
                                        Spacer()
                                        Button("열기") { openPiece(piece) }
                                            .disabled(!store.isEnabled(piece) || store.pieceUpdates[piece.id]?.changesInstallation == true)
                                            .accessibilityLabel("\(piece.revision.manifest.title) 열기")
                                    }
                                    PieceManagementActions(piece: piece)
                                }
                                .panel(colors)
                            }
                        }
                    case .marketplace:
                        PieceCatalog(colors: colors)
                    case .settings:
                        Text("보드 설정").font(.title3.bold())
                        ShellSettings(variant: variant, colors: colors)
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("피스 자동 업데이트", isOn: $store.automaticPieceUpdates).toggleStyle(.switch)
                            Text("앱을 열 때와 실행 중 1시간마다 기본 브랜치를 확인합니다.").font(.callout)
                        }
                        .panel(colors)
                        PieceSettings(colors: colors)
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

    private func sidebar(_ colors: ShellColors) -> some View {
        let visiblePieces = store.installedPieces.filter { store.isEnabled($0) && store.showsInSidebar($0) }
        let collapsed = store.sidebarCollapsed
        return ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(store.menuOrder) { page in
                    sidebarButton(page.title, icon: page.systemImage, selected: activeRuntime == nil && page == store.page, colors: colors) {
                        closePiece()
                        store.page = page
                    }
                }
                if !visiblePieces.isEmpty {
                    Divider().padding(.vertical, 4)
                    ForEach(visiblePieces) { piece in
                        let icon = store.presentation(for: piece).sidebar?.icon ?? "puzzlepiece"
                        sidebarButton(piece.revision.manifest.title, icon: icon, selected: activeRuntime?.pieceID == piece.id, colors: colors) {
                            openPiece(piece)
                        }
                .disabled(store.pieceUpdates[piece.id]?.changesInstallation == true)
                    }
                }
            }
            .padding(.horizontal, collapsed ? 8 : 12)
            .padding(.vertical, 14)
        }
        .frame(width: collapsed ? 56 : 196)
        .background(colors.panel.fill)
        .overlay(alignment: .trailing) { colors.panel.ink.opacity(0.1).frame(width: 1) }
    }

    private func sidebarButton(_ title: String, icon: String, selected: Bool, colors: ShellColors, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 20).accessibilityHidden(true)
                if !store.sidebarCollapsed {
                    Text(title).lineLimit(1)
                }
            }
            .font(.system(size: 14, weight: selected ? .semibold : .regular))
            .frame(maxWidth: .infinity, alignment: store.sidebarCollapsed ? .center : .leading)
            .padding(.horizontal, store.sidebarCollapsed ? 0 : 12)
            .frame(height: 37)
            .foregroundStyle(selected ? colors.accent.ink : colors.panel.ink)
            .background(selected ? colors.accent.fill : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(store.sidebarCollapsed ? title : "")
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func openPiece(_ piece: InstalledPiece) {
        guard activeRuntime?.pieceID != piece.id else { return }
        do {
            guard store.isEnabled(piece) else { throw PieceRuntimeError.disabled }
            guard store.pieceUpdates[piece.id]?.changesInstallation != true else { throw PieceRuntimeError.installationInProgress }
            guard let location = store.runtimeLocation(for: piece) else { throw PieceRuntimeError.missingLibrary }
            let runtime = try PieceRuntime(piece: piece, libraryURL: location.library, dataDirectory: location.data)
            closePiece()
            activeRuntime = runtime
            store.setActivePiece(runtime.pieceID)
        } catch {
            runtimeError = error.localizedDescription
        }
    }

    private func closePiece() {
        guard activeRuntime != nil else { return }
        activeRuntime?.close()
        activeRuntime = nil
        store.setActivePiece(nil)
    }
}

private struct PieceManagementActions: View {
    @EnvironmentObject private var store: ShellStore
    let piece: InstalledPiece

    var body: some View {
        let status = store.pieceUpdates[piece.id]
        let enabled = store.isEnabled(piece)
        HStack {
            Text(enabled ? "켜짐" : "꺼짐").font(.callout)
            Button(enabled ? "끄기" : "켜기") { store.setEnabled(!enabled, for: piece) }
                .disabled(status?.changesInstallation == true)
            Spacer()
            Button("설치 해제", role: .destructive) { Task { await store.uninstallPiece(piece) } }
                .disabled(status?.isBusy == true)
        }

        switch status {
        case .checking:
            ProgressView("업데이트 확인 중").controlSize(.small)
        case .current:
            updateMessage("최신 상태")
        case .noNewerVersion(let version):
            updateMessage("기본 브랜치 버전 \(version) · 설치 버전 유지")
        case .versionMissing:
            updateMessage("기본 브랜치에 버전이 지정되지 않았습니다.")
        case .sourceBuildMissing(let version):
            updateMessage("새 버전 \(version) · 실행 파일 선언(runtimeRelease 또는 runtimeBuild)이 필요합니다.")
        case .available(let revision, let version):
            HStack {
                Text("새 버전 \(version.description) · \(revision.branch)").font(.callout)
                Button("업데이트") { Task { await store.updatePiece(piece) } }.buttonStyle(.borderedProminent)
                checkButton
            }
        case .updating:
            ProgressView("새 버전 검증 및 빌드 중").controlSize(.small)
        case .removing:
            ProgressView("설치 해제 중").controlSize(.small)
        case .failed(let message):
            Text(message).font(.callout)
            checkButton
        case nil:
            checkButton
        }
    }

    private func updateMessage(_ message: String) -> some View {
        HStack {
            Text(message).font(.callout)
            checkButton
        }
    }

    private var checkButton: some View {
        Button("업데이트 확인") { Task { await store.checkForUpdate(piece) } }
    }
}

private struct PieceSettings: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var errorMessage: String?
    let colors: ShellColors

    var body: some View {
        let pieces = store.installedPieces.filter { piece in
            let presentation = store.presentation(for: piece)
            return presentation.sidebar != nil || !presentation.toggles.isEmpty
        }
        if !pieces.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("피스 설정").font(.title3.bold())
                ForEach(pieces) { piece in
                    let presentation = store.presentation(for: piece)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(piece.revision.manifest.title).font(.headline)
                        if presentation.sidebar != nil {
                            Toggle("사이드바에 표시", isOn: Binding(
                                get: { store.showsInSidebar(piece) },
                                set: { store.setSidebarVisibility($0, for: piece) }
                            ))
                            .accessibilityLabel("\(piece.revision.manifest.title) 사이드바에 표시")
                        }
                        ForEach(presentation.toggles) { toggle in
                            Toggle(toggle.title, isOn: Binding(
                                get: { store.settingValue(toggle, in: piece) },
                                set: { value in
                                    do {
                                        try store.setSetting(value, for: toggle, in: piece)
                                        errorMessage = nil
                                    } catch {
                                        errorMessage = "\(piece.revision.manifest.title)의 설정을 저장할 수 없습니다."
                                    }
                                }
                            ))
                        }
                    }
                    .toggleStyle(.switch)
                    .panel(colors)
                }
                if let errorMessage { Text(errorMessage).font(.callout) }
            }
        }
    }
}

private struct PieceCatalog: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var repositoryAddress = ""
    @LocalState private var errorMessage: String?
    let colors: ShellColors

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("저장소 주소").font(.headline)
            HStack(spacing: 10) {
                TextField("저장소 주소", text: $repositoryAddress, prompt: Text("https://github.com/owner/repo"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(register)
                    .onChange(of: repositoryAddress) { _, _ in errorMessage = nil }
                Button("피스 등록", action: register)
                    .buttonStyle(.borderedProminent)
                    .disabled(repositoryAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .environment(\.colorScheme, colors.panel.ink == .black ? .light : .dark)
            if let errorMessage {
                Text(errorMessage).font(.callout)
            }
        }
        .panel(colors)

        if store.registeredPieces.isEmpty {
            Text("등록된 피스가 없습니다.").panel(colors)
        } else {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.registeredPieces) { piece in
                    PieceCatalogRow(piece: piece, colors: colors)
                }
            }
        }
    }

    private func register() {
        do {
            try store.registerPiece(repositoryAddress: repositoryAddress)
            repositoryAddress = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PieceCatalogRow: View {
    @EnvironmentObject private var store: ShellStore
    let piece: RegisteredPiece
    let colors: ShellColors

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(piece.name).font(.headline).lineLimit(1)
                    Text(piece.repositoryURL.absoluteString)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Link("저장소 열기", destination: piece.repositoryURL)
                    .fixedSize()
                    .accessibilityLabel("\(piece.name) 저장소 열기")
            }

            if let installed = store.installedPieces.first(where: { $0.repositoryID == piece.id }) {
                Text("설치됨 · \(installed.revision.manifest.versionLabel) · \(installed.revision.branch)").font(.callout)
                PieceManagementActions(piece: installed)
            } else {
                switch store.pieceStatuses[piece.id] {
                case .verifying:
                    ProgressView("기본 브랜치 검증 중").controlSize(.small)
                case .verified(let revision):
                    HStack {
                        Text("검증 통과 · \(revision.manifest.versionLabel) · \(revision.branch)").font(.callout)
                        Button("설치") { Task { await store.installPiece(piece) } }
                            .buttonStyle(.borderedProminent)
                    }
                case .installing:
                    ProgressView("코드 검증 및 빌드 중").controlSize(.small)
                case .failed(let message):
                    Text(message).font(.callout)
                    verifyButton("다시 검증")
                case nil:
                    verifyButton("검증")
                }
                Button("등록 해제", role: .destructive) { store.unregisterPiece(piece) }
                    .buttonStyle(.borderless)
                    .disabled(store.pieceStatuses[piece.id]?.isBusy == true)
            }
        }
        .panel(colors)
    }

    private func verifyButton(_ title: String) -> some View {
        Button(title) { Task { await store.verifyPiece(piece) } }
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
        theme
        menuOrder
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
            Text("사이드바 순서").font(.headline).padding(.bottom, 4)
            ForEach(store.menuOrder) { page in
                HStack(spacing: 10) {
                    Label(page.title, systemImage: page.systemImage)
                    Spacer()
                    moveButton(page, by: -1).disabled(page == store.menuOrder.first)
                    moveButton(page, by: 1).disabled(page == store.menuOrder.last)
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
