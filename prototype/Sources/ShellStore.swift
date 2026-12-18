import Combine
import Foundation
import PeacePieceCore

enum ShellPage: String, Codable, CaseIterable, Identifiable {
    case home, marketplace, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "홈"
        case .marketplace: "둘러보기"
        case .settings: "설정"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .marketplace: "bag"
        case .settings: "gearshape"
        }
    }
}

struct RegisteredPiece: Identifiable, Sendable {
    let id: URL
    let name: String
    let repositoryURL: URL
    var github: GitHubPieceRepository? { GitHubPieceRepository(repositoryURL.absoluteString) }

    init?(repositoryAddress: String) {
        let address = repositoryAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil
        else { return nil }

        components.scheme = scheme
        components.host = host
        components.query = nil
        components.fragment = nil
        if (scheme == "https" && components.port == 443) || (scheme == "http" && components.port == 80) {
            components.port = nil
        }
        var path = components.percentEncodedPath
        while path.last == "/" { path.removeLast() }
        components.percentEncodedPath = path

        guard !path.isEmpty, let repositoryURL = components.url else { return nil }
        let identity = repositoryURL.pathExtension == "git" ? repositoryURL.deletingPathExtension() : repositoryURL
        let name = identity.lastPathComponent
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name != ".", name != "..", name != ".git"
        else { return nil }

        id = identity
        self.name = name
        self.repositoryURL = repositoryURL
    }
}

enum PieceRegistrationError: LocalizedError {
    case invalidAddress, alreadyRegistered, tokenRequiresGitHub

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "http:// 또는 https://로 시작하는 저장소 주소를 입력하세요."
        case .alreadyRegistered: "이미 등록한 피스입니다."
        case .tokenRequiresGitHub: "접근 토큰은 https://github.com/owner/repo 형식의 GitHub 저장소에만 쓸 수 있습니다."
        }
    }
}

enum PieceInstallStatus {
    case verifying, verified(PieceRevision), installing, failed(String)

    var isBusy: Bool {
        switch self {
        case .verifying, .installing: true
        case .verified, .failed: false
        }
    }
}

enum PieceUpdateStatus {
    case checking, current, noNewerVersion(PieceVersion), versionMissing, sourceBuildMissing(PieceVersion)
    case available(PieceRevision, PieceVersion), updating, removing, failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .updating, .removing: true
        default: false
        }
    }

    var changesInstallation: Bool {
        switch self {
        case .updating, .removing: true
        default: false
        }
    }
}

enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "시스템"
        case .light: "밝게"
        case .dark: "어둡게"
        }
    }
}

enum PaletteVariant: String, Codable, CaseIterable {
    case light, dark
}

enum PaletteRole: String, Codable, CaseIterable, Identifiable {
    case dominant, secondary, accent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dominant: "바탕"
        case .secondary: "보조"
        case .accent: "강조"
        }
    }
}

enum PalettePreset: String, CaseIterable, Identifiable {
    case standard, sage, ocean, lavender, sand

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: "기본"
        case .sage: "세이지"
        case .ocean: "오션"
        case .lavender: "라벤더"
        case .sand: "샌드"
        }
    }

    func palette(for variant: PaletteVariant) -> ThemePalette {
        let colors: (dominant: String, secondary: String, accent: String)
        switch (self, variant) {
        case (.standard, _): return ThemePalette(variant: variant)
        case (.sage, .light): colors = ("#F3F6F0", "#DFE8D9", "#356652")
        case (.sage, .dark): colors = ("#17221D", "#23352C", "#91C6A4")
        case (.ocean, .light): colors = ("#EFF7FA", "#DAEAF2", "#176D89")
        case (.ocean, .dark): colors = ("#151F2B", "#203748", "#74C6E2")
        case (.lavender, .light): colors = ("#F7F4FA", "#E9E1F2", "#7047A6")
        case (.lavender, .dark): colors = ("#221A2C", "#362A45", "#BAA0ED")
        case (.sand, .light): colors = ("#FCF5E9", "#EFE2CC", "#9E562C")
        case (.sand, .dark): colors = ("#272019", "#3D3025", "#E6AC78")
        }
        return ThemePalette(variant: variant, overrides: [
            PaletteRole.dominant.rawValue: colors.dominant,
            PaletteRole.secondary.rawValue: colors.secondary,
            PaletteRole.accent.rawValue: colors.accent
        ])
    }
}

struct ThemePalette: Codable {
    fileprivate let variant: PaletteVariant
    fileprivate var overrides: [String: String] = [:]

    func hex(for role: PaletteRole) -> String {
        if let saved = overrides[role.rawValue], let color = Self.normalizedHex(saved) {
            return color
        }
        switch (variant, role) {
        case (.light, .dominant): return "#F4F6FA"
        case (.light, .secondary): return "#E3E9F4"
        case (.light, .accent): return "#3155CA"
        case (.dark, .dominant): return "#171B24"
        case (.dark, .secondary): return "#252D3E"
        case (.dark, .accent): return "#91ACFF"
        }
    }

    func matches(_ other: ThemePalette) -> Bool {
        PaletteRole.allCases.allSatisfy { hex(for: $0) == other.hex(for: $0) }
    }

    fileprivate static func normalizedHex(_ value: String) -> String? {
        guard value.utf8.count == 7, value.first == "#",
              value.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit })
        else { return nil }
        return value.uppercased()
    }
}

@MainActor
final class ShellStore: ObservableObject {
    private enum Key {
        static let menuOrder = "shell.menuOrder"
        static let themeMode = "shell.themeMode"
        static let pieceRepositories = "shell.pieceRepositories"
        static let pieceSidebarVisibility = "shell.pieceSidebarVisibility"
        static let automaticPieceUpdates = "shell.automaticPieceUpdates"
        static let pieceEnabled = "shell.pieceEnabled"
        static let sidebarCollapsed = "shell.sidebarCollapsed"

        static func palette(_ variant: PaletteVariant) -> String { "shell.palette.\(variant.rawValue)" }
    }

    private let defaults: UserDefaults
    private let installer: PieceInstaller
    private let backgroundServices: PieceBackgroundServices
    @Published private(set) var menuOrder: [ShellPage] {
        didSet { defaults.set(menuOrder.map(\.rawValue), forKey: Key.menuOrder) }
    }
    @Published private(set) var registeredPieces: [RegisteredPiece] {
        didSet { defaults.set(registeredPieces.map(\.repositoryURL.absoluteString), forKey: Key.pieceRepositories) }
    }
    @Published private(set) var installedPieces: [InstalledPiece]
    @Published private(set) var pieceStatuses: [URL: PieceInstallStatus] = [:]
    @Published private(set) var pieceUpdates: [String: PieceUpdateStatus] = [:]
    @Published private(set) var backgroundErrors: [String: String] = [:]
    @Published private var changingBackgroundServices: Set<String> = []
    @Published private var pieceConfigurations: [String: PieceConfiguration]
    @Published private var sidebarVisibility: [String: Bool] {
        didSet { defaults.set(sidebarVisibility, forKey: Key.pieceSidebarVisibility) }
    }
    @Published private var pieceEnabled: [String: Bool] {
        didSet { defaults.set(pieceEnabled, forKey: Key.pieceEnabled) }
    }
    @Published private var palettes: [PaletteVariant: ThemePalette]

    @Published var page: ShellPage = .home
    /// The piece shown in the main area. Other open pieces keep running, hidden, so their work survives switching.
    @Published private(set) var activePieceID: String?
    /// Pieces opened in the main area that have not been closed, keyed by piece ID.
    @Published private(set) var openRuntimes: [String: PieceRuntime] = [:]
    private var settingsRuntimes: [ObjectIdentifier: PieceRuntime] = [:]
    /// Pieces whose module settings currently show a surface of an open runtime.
    private var settingsViewers: [String: Int] = [:]

    @Published var automaticPieceUpdates: Bool {
        didSet { defaults.set(automaticPieceUpdates, forKey: Key.automaticPieceUpdates) }
    }

    @Published var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Key.themeMode) }
    }

    @Published var sidebarCollapsed: Bool {
        didSet { defaults.set(sidebarCollapsed, forKey: Key.sidebarCollapsed) }
    }

    init(defaults: UserDefaults = .standard, installer: PieceInstaller = PieceInstaller()) {
        self.defaults = defaults
        self.installer = installer
        backgroundServices = PieceBackgroundServices(
            directory: installer.directory.deletingLastPathComponent().appending(path: "Background", directoryHint: .isDirectory)
        )
        let pieces = installer.installedPieces()
        installedPieces = pieces
        pieceConfigurations = Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, installer.configuration(for: $0)) })
        sidebarVisibility = defaults.dictionary(forKey: Key.pieceSidebarVisibility)?.compactMapValues { $0 as? Bool } ?? [:]
        pieceEnabled = defaults.dictionary(forKey: Key.pieceEnabled)?.compactMapValues { $0 as? Bool } ?? [:]
        automaticPieceUpdates = defaults.bool(forKey: Key.automaticPieceUpdates)
        themeMode = defaults.string(forKey: Key.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .system
        sidebarCollapsed = defaults.bool(forKey: Key.sidebarCollapsed)
        let savedRepositories = defaults.stringArray(forKey: Key.pieceRepositories) ?? []
        var seenRepositories = Set<URL>()
        registeredPieces = savedRepositories.compactMap(RegisteredPiece.init(repositoryAddress:))
            .filter { seenRepositories.insert($0.id).inserted }

        // Keep known entries once, then append any pages missing from older settings.
        let saved = defaults.stringArray(forKey: Key.menuOrder) ?? []
        var order: [ShellPage] = []
        for page in saved.compactMap(ShellPage.init(rawValue:)) + ShellPage.allCases where !order.contains(page) {
            order.append(page)
        }
        menuOrder = order

        var palettes: [PaletteVariant: ThemePalette] = [:]
        for variant in PaletteVariant.allCases {
            let saved = defaults.dictionary(forKey: Key.palette(variant)) ?? [:]
            palettes[variant] = ThemePalette(variant: variant, overrides: saved.compactMapValues { $0 as? String })
        }
        self.palettes = palettes

        for piece in pieces where isEnabled(piece) {
            try? ensureBackgroundService(for: piece)
        }
    }

    func registerPiece(repositoryAddress: String, token: String = "") throws {
        guard let piece = RegisteredPiece(repositoryAddress: repositoryAddress) else {
            throw PieceRegistrationError.invalidAddress
        }
        guard !registeredPieces.contains(where: {
            $0.id == piece.id || (piece.github != nil && piece.github == $0.github)
        }) else {
            throw PieceRegistrationError.alreadyRegistered
        }
        if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let github = piece.github else { throw PieceRegistrationError.tokenRequiresGitHub }
            try GitHubRepositoryCredentials().save(token, for: github)
        }
        registeredPieces.insert(piece, at: 0)
    }

    func verifyPiece(_ piece: RegisteredPiece) async {
        guard pieceStatuses[piece.id]?.isBusy != true,
              !installedPieces.contains(where: { $0.repositoryID == piece.id }) else { return }
        pieceStatuses[piece.id] = .verifying
        do {
            let revision = try await Task.detached(priority: .userInitiated) { [installer] in
                try installer.verify(piece)
            }.value
            pieceStatuses[piece.id] = .verified(revision)
        } catch {
            pieceStatuses[piece.id] = .failed(error.localizedDescription)
        }
    }

    func installPiece(_ piece: RegisteredPiece) async {
        guard case let .verified(revision)? = pieceStatuses[piece.id] else { return }
        pieceStatuses[piece.id] = .installing
        do {
            let installed = try await Task.detached(priority: .userInitiated) { [installer] in
                try installer.install(piece, verified: revision)
            }.value
            pieceConfigurations[installed.id] = installer.configuration(for: installed)
            pieceEnabled[installed.id] = false
            installedPieces.append(installed)
            installedPieces.sort { $0.id < $1.id }
            pieceStatuses[piece.id] = nil
        } catch {
            pieceStatuses[piece.id] = .failed(error.localizedDescription)
        }
    }

    func checkForUpdate(_ piece: InstalledPiece) async {
        guard installedPieces.contains(piece), pieceUpdates[piece.id]?.isBusy != true,
              let repository = repository(for: piece) else { return }
        pieceUpdates[piece.id] = .checking
        do {
            let candidate = try await Task.detached(priority: .utility) { [installer] () -> PieceRevision? in
                guard try installer.remoteHead(for: repository) != piece.revision.head else { return nil }
                return try installer.verify(repository, requiresRuntime: false)
            }.value
            guard let candidate else {
                pieceUpdates[piece.id] = .current
                return
            }
            guard candidate.manifest.id == piece.id else { throw PieceInstallError.updateIDChanged }
            guard let version = candidate.manifest.version else {
                pieceUpdates[piece.id] = .versionMissing
                return
            }
            if version <= piece.updateBaseline {
                pieceUpdates[piece.id] = .noNewerVersion(version)
            } else if !candidate.manifest.declaresRuntime {
                pieceUpdates[piece.id] = .sourceBuildMissing(version)
            } else {
                pieceUpdates[piece.id] = .available(candidate, version)
            }
        } catch {
            pieceUpdates[piece.id] = .failed(error.localizedDescription)
        }
    }

    func updatePiece(_ piece: InstalledPiece) async {
        guard installedPieces.contains(piece), !isPieceActive(piece.id), !isChangingInstallation(piece),
              case let .available(revision, _)? = pieceUpdates[piece.id], let repository = repository(for: piece) else { return }
        closeRuntime(for: piece.id)
        pieceUpdates[piece.id] = .updating
        do {
            if piece.revision.manifest.runtimeBackground == true {
                // Once shutdown starts, finish it even if the automatic update loop is cancelled.
                try await Task { try await backgroundServices.stop(piece.id) }.value
                backgroundErrors[piece.id] = nil
            }
            let replacement = try await Task.detached(priority: .userInitiated) { [installer] in
                try installer.update(piece, from: repository, verified: revision)
            }.value
            if let index = installedPieces.firstIndex(of: piece) {
                pieceConfigurations[piece.id] = installer.configuration(for: replacement)
                installedPieces[index] = replacement
                if isEnabled(replacement) { try? ensureBackgroundService(for: replacement) }
            }
            pieceUpdates[piece.id] = .current
        } catch {
            if isEnabled(piece) { try? ensureBackgroundService(for: piece) }
            pieceUpdates[piece.id] = .failed(error.localizedDescription)
        }
    }

    func runAutomaticPieceUpdates() async {
        while automaticPieceUpdates && !Task.isCancelled {
            for piece in installedPieces {
                guard automaticPieceUpdates && !Task.isCancelled else { return }
                await checkForUpdate(piece)
                guard automaticPieceUpdates && !Task.isCancelled else { return }
                await updatePiece(piece)
            }
            do { try await Task.sleep(for: .seconds(3600)) } catch { return }
        }
    }

    private func repository(for piece: InstalledPiece) -> RegisteredPiece? {
        registeredPieces.first(where: { $0.id == piece.repositoryID })
            ?? RegisteredPiece(repositoryAddress: (piece.repositoryURL ?? piece.repositoryID).absoluteString)
    }

    func uninstallPiece(_ piece: InstalledPiece) async {
        guard installedPieces.contains(piece), !isPieceActive(piece.id), pieceUpdates[piece.id]?.isBusy != true,
              !isChangingInstallation(piece) else { return }
        closeRuntime(for: piece.id)
        pieceUpdates[piece.id] = .removing
        do {
            if piece.revision.manifest.runtimeBackground == true { try await backgroundServices.stop(piece.id) }
            try await Task.detached(priority: .userInitiated) { [installer] in
                try installer.uninstall(piece)
            }.value
            if piece.revision.manifest.runtimeBackground == true { backgroundServices.discardFiles(for: piece.id) }
            installedPieces.removeAll { $0.id == piece.id }
            pieceConfigurations[piece.id] = nil
            backgroundErrors[piece.id] = nil
            pieceUpdates[piece.id] = nil
        } catch {
            if isEnabled(piece) { try? ensureBackgroundService(for: piece) }
            pieceUpdates[piece.id] = .failed(error.localizedDescription)
        }
    }

    func unregisterPiece(_ piece: RegisteredPiece) throws {
        guard pieceStatuses[piece.id]?.isBusy != true,
              !installedPieces.contains(where: { $0.repositoryID == piece.id }) else { return }
        if let github = piece.github,
           !registeredPieces.contains(where: { $0.id != piece.id && $0.github == github }),
           !installedPieces.contains(where: { repository(for: $0)?.github == github }) {
            try GitHubRepositoryCredentials().remove(for: github)
        }
        registeredPieces.removeAll { $0.id == piece.id }
        pieceStatuses[piece.id] = nil
    }

    func repositoryAccessChanged(_ piece: RegisteredPiece) {
        if pieceStatuses[piece.id]?.isBusy != true { pieceStatuses[piece.id] = nil }
        if let installed = installedPieces.first(where: { $0.repositoryID == piece.id }),
           pieceUpdates[installed.id]?.isBusy != true {
            pieceUpdates[installed.id] = nil
        }
    }

    var activeRuntime: PieceRuntime? { activePieceID.flatMap { openRuntimes[$0] } }

    /// Shows an open runtime in the main area; the previously shown piece stays open, hidden.
    func showRuntime(_ runtime: PieceRuntime) {
        openRuntimes[runtime.pieceID] = runtime
        setActivePiece(runtime.pieceID)
    }

    /// Hides the shown piece without stopping it.
    func hideActivePiece() {
        setActivePiece(nil)
    }

    /// Stops an open piece. Its work is lost, so only Close, turning the piece off, updating or
    /// uninstalling it and quitting the board call this.
    func closeRuntime(for id: String) {
        guard let runtime = openRuntimes.removeValue(forKey: id) else { return }
        if activePieceID == id { activePieceID = nil }
        runtime.close()
        applyDeferredPieceUpdate(id)
    }

    func closeAllRuntimes() {
        closeSettingsRuntimes()
        for id in Array(openRuntimes.keys) { closeRuntime(for: id) }
    }

    func beginSettingsView(of id: String) {
        settingsViewers[id, default: 0] += 1
    }

    func endSettingsView(of id: String) {
        guard let count = settingsViewers[id] else { return }
        settingsViewers[id] = count > 1 ? count - 1 : nil
        applyDeferredPieceUpdate(id)
    }

    private func setActivePiece(_ id: String?) {
        let previous = activePieceID
        if previous != id { activePieceID = id }
        if let previous, previous != id { applyDeferredPieceUpdate(previous) }
    }

    func trackSettingsRuntime(_ runtime: PieceRuntime) {
        settingsRuntimes[ObjectIdentifier(runtime)] = runtime
    }

    func takeSettingsRuntime(for id: String) -> PieceRuntime? {
        guard let key = settingsRuntimes.first(where: { $0.value.pieceID == id })?.key else { return nil }
        return settingsRuntimes.removeValue(forKey: key)
    }

    func closeSettingsRuntime(_ runtime: PieceRuntime) {
        guard settingsRuntimes.removeValue(forKey: ObjectIdentifier(runtime)) != nil else { return }
        runtime.close()
        applyDeferredPieceUpdate(runtime.pieceID)
    }

    func closeSettingsRuntimes() {
        for runtime in Array(settingsRuntimes.values) { closeSettingsRuntime(runtime) }
    }

    /// A piece is active while it is on screen. A hidden open piece does not block an update:
    /// the update closes it first.
    private func isPieceActive(_ id: String) -> Bool {
        activePieceID == id || settingsViewers[id] != nil || settingsRuntimes.values.contains { $0.pieceID == id }
    }

    private func applyDeferredPieceUpdate(_ id: String) {
        guard automaticPieceUpdates, !isPieceActive(id),
              let piece = installedPieces.first(where: { $0.id == id }),
              case .available? = pieceUpdates[id] else { return }
        Task { [weak self] in
            guard let self, self.automaticPieceUpdates else { return }
            await self.updatePiece(piece)
        }
    }

    func isEnabled(_ piece: InstalledPiece) -> Bool {
        pieceEnabled[piece.id] ?? true
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, for piece: InstalledPiece) async -> Bool {
        guard installedPieces.contains(piece), !isChangingInstallation(piece) else { return false }
        do {
            if piece.revision.manifest.runtimeBackground == true {
                changingBackgroundServices.insert(piece.id)
                defer { changingBackgroundServices.remove(piece.id) }
                if enabled {
                    try ensureBackgroundService(for: piece)
                } else {
                    try await backgroundServices.stop(piece.id)
                    backgroundErrors[piece.id] = nil
                }
            }
        } catch {
            backgroundErrors[piece.id] = error.localizedDescription
            return false
        }
        pieceEnabled[piece.id] = enabled
        if !enabled {
            closeRuntime(for: piece.id)
            applyDeferredPieceUpdate(piece.id)
        }
        return true
    }

    func isChangingInstallation(_ piece: InstalledPiece) -> Bool {
        pieceUpdates[piece.id]?.changesInstallation == true || changingBackgroundServices.contains(piece.id)
    }

    func ensureBackgroundService(for piece: InstalledPiece) throws {
        guard piece.revision.manifest.runtimeBackground == true else { return }
        do {
            guard let location = installer.runtimeLocation(for: piece) else { throw PieceRuntimeError.missingLibrary }
            try backgroundServices.start(piece.id, library: location.library, data: location.data)
            if backgroundErrors[piece.id] != nil { backgroundErrors[piece.id] = nil }
        } catch {
            backgroundErrors[piece.id] = error.localizedDescription
            throw error
        }
    }

    func isEnabled(_ id: String) -> Bool {
        guard let piece = installedPieces.first(where: { $0.id == id }) else { return false }
        return isEnabled(piece)
    }

    func runtimeLocation(for piece: InstalledPiece) -> (library: URL, data: URL)? {
        installer.runtimeLocation(for: piece)
    }

    func presentation(for piece: InstalledPiece) -> PiecePresentation {
        pieceConfigurations[piece.id]?.presentation ?? .empty
    }

    func showsInSidebar(_ piece: InstalledPiece) -> Bool {
        guard let sidebar = presentation(for: piece).sidebar else { return false }
        return sidebarVisibility[piece.id] ?? sidebar.visibleByDefault ?? true
    }

    func setSidebarVisibility(_ visible: Bool, for piece: InstalledPiece) {
        guard presentation(for: piece).sidebar != nil else { return }
        sidebarVisibility[piece.id] = visible
    }

    func settingValue(_ toggle: PieceToggle, in piece: InstalledPiece) -> Bool {
        pieceConfigurations[piece.id]?.settings.value(for: toggle) ?? toggle.defaultValue
    }

    func setSetting(_ value: Bool, for toggle: PieceToggle, in piece: InstalledPiece) throws {
        guard var configuration = pieceConfigurations[piece.id], configuration.presentation.toggles.contains(toggle) else { return }
        try installer.write(value, for: toggle, in: piece)
        configuration.settings.set(value, for: toggle)
        pieceConfigurations[piece.id] = configuration
    }

    func reloadSettings(for piece: InstalledPiece) {
        guard installedPieces.contains(piece) else { return }
        pieceConfigurations[piece.id] = installer.configuration(for: piece)
    }

    func hasCustomSettings(for piece: InstalledPiece) -> Bool {
        pieceConfigurations[piece.id]?.settings.hasCustomValues ?? false
    }

    func resetSettings(for piece: InstalledPiece) throws {
        guard let configuration = pieceConfigurations[piece.id] else { return }
        defer { reloadSettings(for: piece) }
        for toggle in configuration.presentation.toggles {
            try installer.write(toggle.defaultValue, for: toggle, in: piece)
        }
    }

    func moveMenu(_ page: ShellPage, by offset: Int) {
        guard offset == -1 || offset == 1,
              let source = menuOrder.firstIndex(of: page),
              menuOrder.indices.contains(source + offset)
        else { return }
        menuOrder.swapAt(source, source + offset)
    }

    func palette(_ variant: PaletteVariant) -> ThemePalette {
        palettes[variant] ?? ThemePalette(variant: variant)
    }

    func setColor(_ hex: String, for role: PaletteRole, in variant: PaletteVariant) {
        guard let color = ThemePalette.normalizedHex(hex) else { return }
        var palette = palette(variant)
        palette.overrides[role.rawValue] = color
        setPalette(palette)
    }

    func setPalette(_ palette: ThemePalette) {
        palettes[palette.variant] = palette
        let key = Key.palette(palette.variant)
        if palette.overrides.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(palette.overrides, forKey: key)
        }
    }
}
