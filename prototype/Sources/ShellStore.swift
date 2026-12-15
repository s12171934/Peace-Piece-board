import Combine
import Foundation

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

        static func palette(_ variant: PaletteVariant) -> String { "shell.palette.\(variant.rawValue)" }
    }

    private let defaults: UserDefaults
    @Published private(set) var menuOrder: [ShellPage] {
        didSet { defaults.set(menuOrder.map(\.rawValue), forKey: Key.menuOrder) }
    }
    @Published private var palettes: [PaletteVariant: ThemePalette]

    @Published var page: ShellPage = .home

    @Published var themeMode: ThemeMode {
        didSet { defaults.set(themeMode.rawValue, forKey: Key.themeMode) }
    }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        themeMode = defaults.string(forKey: Key.themeMode).flatMap(ThemeMode.init(rawValue:)) ?? .system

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
