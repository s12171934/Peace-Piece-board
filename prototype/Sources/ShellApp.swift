import AppKit
import PeacePieceCore
import SwiftUI

// Use the property wrapper when Command Line Tools ships without the @State macro plugin.
private typealias LocalState<Value> = SwiftUI.State<Value>

@main
struct ShellEntry {
    @MainActor
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == ShellUpdatePackage.applyArgument {
            do {
                try ShellUpdatePackage.apply(arguments, installed: Bundle.main.bundleURL)
                exit(0)
            } catch {
                NSLog("보드 업데이트 실패: %@", error.localizedDescription)
                exit(1)
            }
        }
        ShellApp.main()
    }
}

struct ShellApp: App {
    @StateObject private var store = ShellStore()
    @NSApplicationDelegateAdaptor(ShellAppLifecycle.self) private var lifecycle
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
                .environmentObject(lifecycle.updater)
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

@MainActor
final class ShellAppLifecycle: NSObject, NSApplicationDelegate {
    let updater = ShellUpdater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.scheduleAutomaticUpdates()
    }

    func applicationWillTerminate(_ notification: Notification) {
        updater.applicationWillTerminate()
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
    @LocalState private var showsOpenPieceSettings = false
    @LocalState private var settingsTarget: String?
    @LocalState private var runtimeError: String?

    var body: some View {
        let variant: PaletteVariant = scheme == .dark ? .dark : .light
        let palette = store.palette(variant)
        let colors = ShellColors(palette)
        let theme = PieceTheme(
            appearance: variant == .dark ? .dark : .light,
            background: palette.hex(for: .dominant), secondary: palette.hex(for: .secondary),
            accent: palette.hex(for: .accent)
        )
        HStack(spacing: 0) {
            sidebar(colors)
            if let runtime = activeRuntime, !showsOpenPieceSettings {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(runtime.title).font(.title2.bold())
                        Spacer()
                        if let piece = store.installedPieces.first(where: { $0.id == runtime.pieceID }) {
                            Button("피스 설정", systemImage: "gearshape") { showSettings(for: piece) }
                                .labelStyle(.iconOnly)
                            Button("끄기") {
                                Task {
                                    if await store.setEnabled(false, for: piece) {
                                        if activeRuntime?.pieceID == piece.id { closePiece() }
                                    } else {
                                        runtimeError = store.backgroundErrors[piece.id]
                                    }
                                }
                            }
                            .disabled(store.isChangingInstallation(piece))
                        }
                        Button("닫기", action: closePiece)
                    }
                    .padding(16)
                    PieceRuntimeSurface(runtime: runtime, theme: theme)
                        .id(ObjectIdentifier(runtime))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .foregroundStyle(colors.background.ink)
                .background(colors.background.fill)
            } else {
                board(colors, variant: variant, theme: theme)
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
        .onDisappear(perform: closeRuntimes)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in closeRuntimes() }
        .onChange(of: store.page) { _, page in
            if page != .settings || !showsOpenPieceSettings { closePiece() }
        }
        .task(id: store.automaticPieceUpdates) { await store.runAutomaticPieceUpdates() }
        .alert("피스 오류", isPresented: Binding(
            get: { runtimeError != nil }, set: { if !$0 { runtimeError = nil } }
        )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(runtimeError ?? "")
        }
    }

    private func board(_ colors: ShellColors, variant: PaletteVariant, theme: PieceTheme) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(store.page.title).font(.largeTitle.bold())
                Spacer()
                if showsOpenPieceSettings, let runtime = activeRuntime {
                    Button("\(runtime.title) 돌아가기", systemImage: "chevron.backward") {
                        showsOpenPieceSettings = false
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 24)

            ScrollViewReader { scroll in
                ScrollView {
                    boardContent(colors, variant: variant, theme: theme)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 30)
                        .padding(.bottom, 28)
                }
                .id(store.page)
                .onChange(of: settingsTarget, initial: true) { _, target in
                    guard let target, store.page == .settings else { return }
                    scroll.scrollTo(target, anchor: .top)
                    settingsTarget = nil
                }
            }
        }
        .foregroundStyle(colors.background.ink)
        .background(colors.background.fill)
    }

    private func boardContent(_ colors: ShellColors, variant: PaletteVariant, theme: PieceTheme) -> some View {
        LazyVStack(alignment: .leading, spacing: 18) {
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
                                Button("피스 설정", systemImage: "gearshape") { showSettings(for: piece) }
                                Button("열기") { openPiece(piece) }
                                    .disabled(!store.isEnabled(piece) || store.isChangingInstallation(piece))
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
                ShellUpdateControls().panel(colors)
                ShellSettings(variant: variant, colors: colors)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("피스 자동 업데이트", isOn: $store.automaticPieceUpdates).toggleStyle(.switch)
                    Text("앱을 열 때와 실행 중 1시간마다 기본 브랜치를 확인합니다.").font(.callout)
                }
                .panel(colors)
                Text("피스 설정").font(.title3.bold())
                if store.installedPieces.isEmpty {
                    Text("설치한 피스가 없습니다.").panel(colors)
                }
                ForEach(store.installedPieces) { piece in
                    PieceSettingsCard(
                        piece: piece, colors: colors, theme: theme,
                        activeRuntime: activeRuntime?.pieceID == piece.id ? activeRuntime : nil,
                        loadRuntime: loadRuntime
                    ) {
                        if activeRuntime?.pieceID == piece.id { closePiece() }
                    }
                    .id(piece.id)
                }
            }
        }
    }

    private func sidebar(_ colors: ShellColors) -> some View {
        let visiblePieces = store.installedPieces.filter { store.isEnabled($0) && store.showsInSidebar($0) }
        let collapsed = store.sidebarCollapsed
        let showsPiece = activeRuntime != nil && !showsOpenPieceSettings
        return ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(store.menuOrder) { page in
                    sidebarButton(page.title, icon: page.systemImage, selected: !showsPiece && page == store.page, colors: colors) {
                        closePiece()
                        store.page = page
                    }
                }
                if !visiblePieces.isEmpty {
                    Divider().padding(.vertical, 4)
                    ForEach(visiblePieces) { piece in
                        let icon = store.presentation(for: piece).sidebar?.icon ?? "puzzlepiece"
                        sidebarButton(piece.revision.manifest.title, icon: icon, selected: showsPiece && activeRuntime?.pieceID == piece.id, colors: colors) {
                            openPiece(piece)
                        }
                        .disabled(store.isChangingInstallation(piece))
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
        if activeRuntime?.pieceID == piece.id {
            showsOpenPieceSettings = false
            return
        }
        do {
            guard store.isEnabled(piece) else { throw PieceRuntimeError.disabled }
            guard !store.isChangingInstallation(piece) else { throw PieceRuntimeError.installationInProgress }
            let runtime = try store.takeSettingsRuntime(for: piece.id) ?? loadRuntime(piece)
            closePiece()
            activeRuntime = runtime
            store.setActivePiece(runtime.pieceID)
        } catch {
            runtimeError = error.localizedDescription
        }
    }

    private func showSettings(for piece: InstalledPiece) {
        showsOpenPieceSettings = activeRuntime?.pieceID == piece.id
        store.page = .settings
        settingsTarget = piece.id
    }

    private func loadRuntime(_ piece: InstalledPiece) throws -> PieceRuntime {
        guard !store.isChangingInstallation(piece) else { throw PieceRuntimeError.installationInProgress }
        guard let location = store.runtimeLocation(for: piece) else { throw PieceRuntimeError.missingLibrary }
        if store.isEnabled(piece) { try store.ensureBackgroundService(for: piece) }
        return try PieceRuntime(piece: piece, libraryURL: location.library, dataDirectory: location.data)
    }

    private func closeRuntimes() {
        store.closeSettingsRuntimes()
        closePiece()
    }

    private func closePiece() {
        showsOpenPieceSettings = false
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
            Button(enabled ? "끄기" : "켜기") { Task { await store.setEnabled(!enabled, for: piece) } }
                .disabled(store.isChangingInstallation(piece))
            Spacer()
            Button("설치 해제", role: .destructive) { Task { await store.uninstallPiece(piece) } }
                .disabled(status?.isBusy == true || store.isChangingInstallation(piece))
        }
        if let error = store.backgroundErrors[piece.id] {
            Text(error).font(.callout).foregroundStyle(.secondary)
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
                    .disabled(store.hasEnabledBackgroundService(piece) || store.isChangingInstallation(piece))
                checkButton
            }
            if store.hasEnabledBackgroundService(piece) {
                Text("피스를 끄면 백그라운드 작업이 종료되고 업데이트할 수 있습니다.").font(.callout)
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

private struct PieceSettingsCard: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var errorMessage: String?
    let piece: InstalledPiece
    let colors: ShellColors
    let theme: PieceTheme
    let activeRuntime: PieceRuntime?
    let loadRuntime: (InstalledPiece) throws -> PieceRuntime
    let onDisable: () -> Void

    var body: some View {
        let presentation = store.presentation(for: piece)
        VStack(alignment: .leading, spacing: 12) {
            Label(piece.revision.manifest.title, systemImage: presentation.sidebar?.icon ?? "puzzlepiece.extension")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            Toggle("피스 켜기", isOn: Binding(
                get: { store.isEnabled(piece) },
                set: { enabled in
                    Task {
                        if await store.setEnabled(enabled, for: piece), !enabled { onDisable() }
                    }
                }
            ))
            .disabled(store.isChangingInstallation(piece))

            if let error = store.backgroundErrors[piece.id] {
                Text(error).foregroundStyle(.secondary)
            }
            if presentation.sidebar != nil {
                Toggle("사이드바에 표시", isOn: Binding(
                    get: { store.showsInSidebar(piece) },
                    set: { store.setSidebarVisibility($0, for: piece) }
                ))
            }
            if piece.revision.manifest.runtimeSettings == true {
                Divider()
                Text("모듈 설정").font(.subheadline.bold())
                PieceModuleSettings(piece: piece, theme: theme, activeRuntime: activeRuntime, loadRuntime: loadRuntime)
                    .id(piece.revision.commit)
            }
            if !presentation.toggles.isEmpty {
                Divider()
                Text("피스 동작").font(.subheadline.bold())
                ForEach(presentation.toggles) { toggle in
                    Toggle(isOn: Binding(
                        get: { store.settingValue(toggle, in: piece) },
                        set: { value in save { try store.setSetting(value, for: toggle, in: piece) } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(toggle.title)
                            if let detail = toggle.detail, !detail.isEmpty {
                                Text(detail).font(.callout).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if store.hasCustomSettings(for: piece) {
                    Button("피스 동작 기본값 복원") { save { try store.resetSettings(for: piece) } }
                }
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }

            Divider()
            LabeledContent("버전", value: piece.revision.manifest.version?.description ?? "미지정")
            LabeledContent("실행 방식", value: piece.runtimeOrigin == .release ? "릴리스 실행 파일" : "네이티브 피스")
            if let url = piece.repositoryURL {
                Link("저장소 열기", destination: url)
            }
        }
        .toggleStyle(.switch)
        .panel(colors)
        .onAppear { store.reloadSettings(for: piece) }
    }

    private func save(_ action: () throws -> Void) {
        do {
            try action()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PieceModuleSettings: View {
    private struct Session {
        let runtime: PieceRuntime
        let surface: NSView
        let ownsRuntime: Bool
    }

    @EnvironmentObject private var store: ShellStore
    @LocalState private var session: Session?
    @LocalState private var errorMessage: String?
    let piece: InstalledPiece
    let theme: PieceTheme
    let activeRuntime: PieceRuntime?
    let loadRuntime: (InstalledPiece) throws -> PieceRuntime

    var body: some View {
        Group {
            if let session {
                PieceRuntimeSurface(runtime: session.runtime, theme: theme, surface: session.surface)
                    .id(ObjectIdentifier(session.surface))
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(store.isChangingInstallation(piece))
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.secondary)
                Button("다시 시도", action: open)
                    .disabled(store.isChangingInstallation(piece))
            } else {
                ProgressView("모듈 설정 불러오는 중").controlSize(.small)
            }
        }
        .onAppear(perform: open)
        .onChange(of: store.isChangingInstallation(piece)) { _, changing in
            if !changing { open() }
        }
        .onChange(of: store.isEnabled(piece)) { _, _ in
            close()
            open()
        }
        .onDisappear(perform: close)
    }

    private func open() {
        guard session == nil, !store.isChangingInstallation(piece) else { return }
        do {
            let runtime = try activeRuntime ?? loadRuntime(piece)
            let ownsRuntime = activeRuntime == nil
            do {
                let surface = try runtime.settingsView()
                if ownsRuntime { store.trackSettingsRuntime(runtime) }
                session = Session(runtime: runtime, surface: surface, ownsRuntime: ownsRuntime)
                errorMessage = nil
            } catch {
                if ownsRuntime { runtime.close() }
                throw error
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func close() {
        guard let session else { return }
        session.surface.removeFromSuperview()
        self.session = nil
        if session.ownsRuntime { store.closeSettingsRuntime(session.runtime) }
    }
}

private struct PieceCatalog: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var repositoryAddress = ""
    @LocalState private var accessToken = ""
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
            Text("GitHub 접근 토큰 (비공개 저장소)").font(.headline)
            SecureField("GitHub 접근 토큰", text: $accessToken, prompt: Text("비공개 저장소일 때만 입력"))
                .textFieldStyle(.roundedBorder)
                .privacySensitive()
                .onSubmit(register)
                .onChange(of: accessToken) { _, _ in errorMessage = nil }
                .environment(\.colorScheme, colors.panel.ink == .black ? .light : .dark)
            if let errorMessage {
                Text(errorMessage).font(.callout)
            }
            Text("비공개 저장소는 이 저장소에 Contents 읽기 권한을 준 토큰을 함께 입력하세요. 등록한 뒤에는 저장소 접근에서 바꿀 수 있습니다.")
                .font(.callout)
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
            try store.registerPiece(repositoryAddress: repositoryAddress, token: accessToken)
            repositoryAddress = ""
            accessToken = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PieceCatalogRow: View {
    @EnvironmentObject private var store: ShellStore
    @LocalState private var showingAccess = false
    @LocalState private var accessError: String?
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
                if piece.github != nil {
                    Button("저장소 접근", systemImage: "key") { showingAccess = true }
                        .disabled(store.pieceStatuses[piece.id]?.isBusy == true ||
                                  store.installedPieces.first(where: { $0.repositoryID == piece.id })
                                      .map { store.pieceUpdates[$0.id]?.isBusy == true } == true)
                }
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
                Button("등록 해제", role: .destructive) {
                    do { try store.unregisterPiece(piece) }
                    catch { accessError = error.localizedDescription }
                }
                    .buttonStyle(.borderless)
                    .disabled(store.pieceStatuses[piece.id]?.isBusy == true)
            }
            if let accessError { Text(accessError).font(.callout) }
        }
        .panel(colors)
        .sheet(isPresented: $showingAccess) {
            if let repository = piece.github {
                GitHubRepositoryAccess(repository: repository) { store.repositoryAccessChanged(piece) }
            }
        }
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
