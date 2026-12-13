import Combine
import Foundation

enum ShellPage: String, Codable, CaseIterable, Identifiable {
    case home, marketplace, settings, scenes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "홈"
        case .marketplace: "마켓플레이스"
        case .settings: "설정"
        case .scenes: "씬"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .marketplace: "bag"
        case .settings: "gearshape"
        case .scenes: "rectangle.on.rectangle"
        }
    }
}

enum ShellModule: String, Codable, CaseIterable, Identifiable {
    case scenes, dictation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scenes: ShellPage.scenes.title
        case .dictation: "받아쓰기"
        }
    }

    var summary: String {
        switch self {
        case .scenes: "초안을 작성하고 화면을 오가며 이어서 편집합니다."
        case .dictation: "실제 녹음이나 전송 없이 받아쓰기를 체험합니다."
        }
    }

    var systemImage: String {
        switch self {
        case .scenes: ShellPage.scenes.systemImage
        case .dictation: "waveform"
        }
    }

    var menuPage: ShellPage? {
        switch self {
        case .scenes: .scenes
        case .dictation: nil
        }
    }
}

enum ModuleInstallState: String, Codable {
    case available, installed, active

    var title: String {
        switch self {
        case .available: "미설치"
        case .installed: "비활성"
        case .active: "활성"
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
        static let largeSceneText = "scenes.largeText"
        static let showSceneCharacterCount = "scenes.showCharacterCount"
        static let showRecordingTimer = "dictation.showRecordingTimer"

        static func state(_ module: ShellModule) -> String { "shell.state.\(module.rawValue)" }
        static func palette(_ variant: PaletteVariant) -> String { "shell.palette.\(variant.rawValue)" }
    }

    private let defaults: UserDefaults
    @Published private var states: [ShellModule: ModuleInstallState]
    @Published private var menuOrder: [ShellPage] {
        didSet { defaults.set(menuOrder.map(\.rawValue), forKey: Key.menuOrder) }
    }
    @Published private var palettes: [PaletteVariant: ThemePalette]

    // Navigation and draft text belong only to the current session.
    @Published var page: ShellPage = .home {
        didSet {
            if !visibleMenu.contains(page) { page = .home }
        }
    }
    @Published var settingsModule: ShellModule? {
        didSet {
            if let module = settingsModule, moduleState(module) == .available {
                settingsModule = nil
            }
        }
    }
    @Published var sceneDraft = ""

    @Published var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Key.themeMode) }
    }
    @Published var largeSceneText: Bool {
        didSet { defaults.set(largeSceneText, forKey: Key.largeSceneText) }
    }
    @Published var showSceneCharacterCount: Bool {
        didSet { defaults.set(showSceneCharacterCount, forKey: Key.showSceneCharacterCount) }
    }
    @Published var showRecordingTimer: Bool {
        didSet { defaults.set(showRecordingTimer, forKey: Key.showRecordingTimer) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        themeMode = defaults.string(forKey: Key.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .system
        largeSceneText = defaults.object(forKey: Key.largeSceneText) as? Bool ?? false
        showSceneCharacterCount = defaults.object(forKey: Key.showSceneCharacterCount) as? Bool ?? true
        showRecordingTimer = defaults.object(forKey: Key.showRecordingTimer) as? Bool ?? true

        var states: [ShellModule: ModuleInstallState] = [:]
        for module in ShellModule.allCases {
            if let saved = defaults.object(forKey: Key.state(module)) {
                states[module] = (saved as? String).flatMap(ModuleInstallState.init(rawValue:)) ?? .available
            } else {
                states[module] = module == .scenes ? .active : .available
            }
        }
        self.states = states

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
    }

    var installedModules: [ShellModule] {
        ShellModule.allCases.filter { moduleState($0) != .available }
    }

    var visibleMenu: [ShellPage] {
        menuOrder.filter { page in
            guard let owner = ShellModule.allCases.first(where: { $0.menuPage == page }) else { return true }
            return moduleState(owner) == .active
        }
    }

    func moduleState(_ module: ShellModule) -> ModuleInstallState {
        states[module] ?? .available
    }

    func install(_ module: ShellModule) {
        guard moduleState(module) == .available else { return }
        update(module, to: .installed)
    }

    func setActive(_ module: ShellModule, _ active: Bool) {
        guard moduleState(module) != .available else { return }
        update(module, to: active ? .active : .installed)
    }

    func remove(_ module: ShellModule) {
        update(module, to: .available)
    }

    private func update(_ module: ShellModule, to state: ModuleInstallState) {
        guard moduleState(module) != state else { return }
        if state != .active, module.menuPage == page { page = .home }
        if state == .available, settingsModule == module { settingsModule = nil }
        states[module] = state
        defaults.set(state.rawValue, forKey: Key.state(module))
    }

    func moveMenu(_ page: ShellPage, by offset: Int) {
        // Swap visible rows in the full order so hidden modules retain their slots.
        let visible = visibleMenu
        guard offset == -1 || offset == 1,
              let row = visible.firstIndex(of: page),
              visible.indices.contains(row + offset),
              let source = menuOrder.firstIndex(of: page),
              let destination = menuOrder.firstIndex(of: visible[row + offset])
        else { return }
        menuOrder.swapAt(source, destination)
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
