import PeacePieceCore
import SwiftUI

@main
struct PeacePieceApp: App {
    var body: some Scene {
        WindowGroup { BoardView() }
    }
}

private struct BoardView: View {
    private enum Page: Hashable { case home, discover, settings }

    private enum Appearance: String, CaseIterable {
        case system, light, dark

        var title: String {
            switch self {
            case .system: "시스템"
            case .light: "밝게"
            case .dark: "어둡게"
            }
        }

        var scheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    @AppStorage("board.appearance") private var appearance = Appearance.system
    @AppStorage("board.repositories") private var repositoriesData = Data()
    @State private var preferences = PiecePreferences()
    @State private var page = Page.home
    @State private var settingsTarget: String?
    @State private var pieces: [WebPiece] = []
    @State private var address = ""
    @State private var accessToken = ""
    @State private var revisions: [GitHubPieceRepository: GitHubPieceRevision] = [:]
    @State private var activeRequest: GitHubPieceRepository?
    @State private var opened: WebPiece?
    @State private var pendingRemoval: WebPiece?
    @State private var accessRepository: GitHubPieceRepository?
    @State private var errorMessage: String?
    @State private var sessions = WebPieceSessions()
    private let library = WebPieceLibrary()
    private let source = GitHubPieceSource()
    private let credentials = GitHubRepositoryCredentials()

    var body: some View {
        TabView(selection: $page) {
            Tab("홈", systemImage: "house", value: .home) {
                NavigationStack {
                    home.navigationTitle("peace piece")
                        .toolbar {
                            if !quickOpenPieces.isEmpty {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Menu("빠른 열기", systemImage: "bolt") {
                                        ForEach(quickOpenPieces) { piece in
                                            Button(piece.title, systemImage: piece.icon) { opened = piece }
                                        }
                                    }
                                }
                            }
                        }
                }
            }
            Tab("둘러보기", systemImage: "square.grid.2x2", value: .discover) {
                NavigationStack { discover.navigationTitle("둘러보기") }
            }
            Tab("설정", systemImage: "gearshape", value: .settings) {
                NavigationStack {
                    settings.navigationTitle("설정")
                }
            }
        }
        .preferredColorScheme(appearance.scheme)
        .task { await initializeBoard() }
        .fullScreenCover(item: $opened) { piece in
            OpenedWebPiece(piece: piece, preferences: preferences, sessions: sessions)
        }
        // Opened pieces stay alive while the board shows other screens; end the ones that were
        // removed, turned off or replaced by another version.
        .onChange(of: pieces.filter { preferences.isEnabled($0) }.map(\.sessionKey)) {
            sessions.retain(pieces.filter { preferences.isEnabled($0) })
        }
        .sheet(item: $accessRepository) { repository in
            GitHubRepositoryAccess(repository: repository) { revisions[repository] = nil }
        }
        .alert("피스 관리", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog("피스를 설치 해제할까요?", isPresented: Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        ), titleVisibility: .visible, presenting: pendingRemoval) { piece in
            Button("설치 해제", role: .destructive) {
                do {
                    try library.remove(piece)
                    preferences.setEnabled(false, for: piece)
                    pieces = library.installed()
                } catch { errorMessage = error.localizedDescription }
            }
        } message: { piece in
            Text(piece.title)
        }
    }

    @ViewBuilder private var home: some View {
        if pieces.isEmpty {
            ContentUnavailableView {
                Label("설치된 피스가 없습니다", systemImage: "puzzlepiece.extension")
            } description: {
                Text("둘러보기에서 iPhone용 웹 피스를 추가할 수 있습니다.")
            } actions: {
                Button("둘러보기") { page = .discover }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            List {
                Section("설치한 피스") {
                    ForEach(pieces) { piece in
                        VStack(alignment: .leading, spacing: 12) {
                            pieceLabel(piece)
                            HStack {
                                Button(preferences.isEnabled(piece) ? "끄기" : "켜기") {
                                    preferences.setEnabled(!preferences.isEnabled(piece), for: piece)
                                }
                                .buttonStyle(.bordered)
                                if preferences.isEnabled(piece) {
                                    Button("열기") { opened = piece }
                                        .buttonStyle(.borderedProminent)
                                        .accessibilityLabel("\(piece.title) 열기")
                                }
                                Spacer()
                                Menu {
                                    Button("피스 설정", systemImage: "gearshape") {
                                        settingsTarget = piece.id
                                        page = .settings
                                    }
                                    Button("설치 해제", role: .destructive) { pendingRemoval = piece }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .accessibilityLabel("\(piece.title) 관리")
                                }
                            }
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
    }

    private var discover: some View {
        List {
            Section {
                TextField("https://github.com/소유자/저장소", text: $address)
                    .accessibilityLabel("GitHub 저장소 주소")
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { register() }
                SecureField("GitHub 접근 토큰 (비공개 저장소)", text: $accessToken)
                    .accessibilityLabel("GitHub 접근 토큰")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .onSubmit { register() }
                Button("피스 등록", systemImage: "link.badge.plus", action: register)
                    .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: {
                Text("비공개 저장소는 이 저장소에 Contents 읽기 권한을 준 토큰을 함께 입력하세요. 등록한 뒤에는 저장소 관리의 저장소 접근에서 바꿀 수 있습니다.")
            }
            if !repositories.isEmpty {
                Section("등록한 피스") {
                    ForEach(repositories) { repository in
                        repositoryRow(repository)
                    }
                }
            }
        }
    }

    private func repositoryRow(_ repository: GitHubPieceRepository) -> some View {
        let revision = revisions[repository]
        let installed = pieces.first { $0.repository == repository }
        return VStack(alignment: .leading, spacing: 8) {
            Text(revision?.manifest.title ?? installed?.title ?? repository.id).font(.headline)
            Text(repository.address).font(.footnote).foregroundStyle(.secondary)
            if let revision {
                Text("검증한 버전 \(revision.manifest.webVersion.description) · \(String(revision.commit.prefix(7)))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                if activeRequest == repository {
                    ProgressView().accessibilityLabel("저장소 읽는 중")
                } else {
                    Button(installed == nil ? "검증" : "업데이트 확인") {
                        Task { await verify(repository) }
                    }
                    .buttonStyle(.bordered)
                    if let revision, installed.map({ $0.version < revision.manifest.webVersion }) ?? true {
                        Button(installed == nil ? "설치" : "업데이트") {
                            Task { await install(revision) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Spacer()
                    Menu {
                        Button("저장소 접근", systemImage: "key") { accessRepository = repository }
                        if installed == nil {
                            Button("등록 해제", role: .destructive) { unregister(repository) }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel("저장소 관리")
                    }
                }
            }
            .disabled(activeRequest != nil)
        }
        .padding(.vertical, 4)
    }

    private var settings: some View {
        ScrollViewReader { scroll in
            Form {
                Section("보드 설정") {
                    Picker("화면 모드", selection: $appearance) {
                        ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                if pieces.isEmpty {
                    Section("피스 설정") {
                        Text("설치한 피스가 없습니다.").foregroundStyle(.secondary)
                    }
                }
                ForEach(pieces) { piece in
                    PieceSettingsSection(piece: piece, preferences: preferences)
                        .id(piece.id)
                }
            }
            .onChange(of: settingsTarget, initial: true) { _, target in
                guard let target else { return }
                scroll.scrollTo(target, anchor: .top)
                settingsTarget = nil
            }
        }
    }

    private func pieceLabel(_ piece: WebPiece) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(piece.title).font(.headline)
                Text(piece.version.description).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: piece.icon)
        }
    }

    private var quickOpenPieces: [WebPiece] {
        pieces.filter { preferences.isEnabled($0) && preferences.showsInQuickOpen($0) }
    }

    private var repositories: [GitHubPieceRepository] {
        (try? JSONDecoder().decode([GitHubPieceRepository].self, from: repositoriesData)) ?? []
    }

    private func saveRepositories(_ records: [GitHubPieceRepository]) {
        if let data = try? JSONEncoder().encode(records) { repositoriesData = data }
    }

    private func register() {
        guard let repository = GitHubPieceRepository(address) else {
            errorMessage = GitHubPieceError.invalidAddress.localizedDescription
            return
        }
        if !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do { try credentials.save(accessToken, for: repository) }
            catch {
                errorMessage = error.localizedDescription
                return
            }
            revisions[repository] = nil
        }
        register(repository)
        address = ""
        accessToken = ""
    }

    private func register(_ repository: GitHubPieceRepository) {
        if !repositories.contains(repository) { saveRepositories([repository] + repositories) }
    }

    private func unregister(_ repository: GitHubPieceRepository) {
        do {
            try credentials.remove(for: repository)
            saveRepositories(repositories.filter { $0 != repository })
            revisions[repository] = nil
        } catch { errorMessage = error.localizedDescription }
    }

    private func verify(_ repository: GitHubPieceRepository) async {
        guard activeRequest == nil else { return }
        activeRequest = repository
        revisions[repository] = nil
        defer { activeRequest = nil }
        do {
            revisions[repository] = try await source.verify(repository, token: credentials.token(for: repository))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func install(_ revision: GitHubPieceRevision) async {
        guard activeRequest == nil else { return }
        activeRequest = revision.repository
        defer { activeRequest = nil }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: folder) }
            try await source.download(revision, to: folder, token: credentials.token(for: revision.repository))
            _ = try library.install(from: folder, repository: revision.repository)
            pieces = library.installed()
            page = .home
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func initializeBoard() async {
        pieces = library.installed()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--install-repository"),
           arguments.indices.contains(flag + 1),
           let repository = GitHubPieceRepository(arguments[flag + 1]) {
            register(repository)
            page = .discover
            await verify(repository)
            if let revision = revisions[repository],
               !pieces.contains(where: { $0.repository == repository && $0.version >= revision.manifest.webVersion }) {
                await install(revision)
            }
            if let piece = pieces.first(where: { $0.repository == repository }) {
                preferences.setEnabled(true, for: piece)
                page = .home
                opened = piece
            }
        }
        #endif
    }
}
