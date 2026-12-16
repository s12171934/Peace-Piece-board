import Foundation

public struct PieceSidebar: Codable, Equatable, Sendable {
    public let icon: String?
    public let visibleByDefault: Bool?
}

public struct PieceToggle: Codable, Equatable, Identifiable, Sendable {
    public let key: String
    public let title: String
    public let defaultValue: Bool
    public let detail: String?

    public var id: String { key }

    fileprivate var isValid: Bool {
        !key.isEmpty && key.utf8.count <= 255 && key != "." && key != ".."
            && !key.contains(where: { "/\\:\0".contains($0) })
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct PiecePresentation: Codable, Equatable, Sendable {
    public let sidebar: PieceSidebar?
    public let settings: [PieceToggle]?

    public static let empty = PiecePresentation(sidebar: nil, settings: nil)

    public init(sidebar: PieceSidebar?, settings: [PieceToggle]?) {
        self.sidebar = sidebar
        self.settings = settings
    }

    public var toggles: [PieceToggle] { settings ?? [] }

    public var isValid: Bool {
        toggles.allSatisfy(\.isValid) && Set(toggles.map { $0.key.lowercased() }).count == toggles.count
    }
}

public struct PieceSettingValues: Sendable {
    public let toggles: [PieceToggle]
    public private(set) var overrides: [String: Bool]

    public init(toggles: [PieceToggle], overrides: [String: Bool] = [:]) {
        self.toggles = toggles
        self.overrides = overrides
    }

    public func value(for toggle: PieceToggle) -> Bool {
        overrides[toggle.key] ?? toggle.defaultValue
    }

    public mutating func set(_ value: Bool, for toggle: PieceToggle) {
        overrides[toggle.key] = value == toggle.defaultValue ? nil : value
    }

    public var resolved: [String: Bool] {
        toggles.reduce(into: [:]) { $0[$1.key] = value(for: $1) }
    }

    public var hasCustomValues: Bool {
        toggles.contains { value(for: $0) != $0.defaultValue }
    }
}
