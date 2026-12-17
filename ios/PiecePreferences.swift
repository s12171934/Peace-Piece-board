import Foundation
import Observation
import PeacePieceCore

@MainActor
@Observable
final class PiecePreferences {
    private struct Overrides: Codable {
        var quickOpen: Bool?
        var settings: [String: Bool] = [:]

        var isEmpty: Bool { quickOpen == nil && settings.isEmpty }
    }

    private let defaults: UserDefaults
    private var enabledIDs: Set<String>
    private var overrides: [String: Overrides]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabledIDs = defaults.data(forKey: "board.enabledPieces").flatMap {
            try? JSONDecoder().decode(Set<String>.self, from: $0)
        } ?? []
        overrides = defaults.data(forKey: "board.pieceOverrides").flatMap {
            try? JSONDecoder().decode([String: Overrides].self, from: $0)
        } ?? [:]
    }

    func isEnabled(_ piece: WebPiece) -> Bool {
        enabledIDs.contains(piece.id)
    }

    func setEnabled(_ enabled: Bool, for piece: WebPiece) {
        if enabled { enabledIDs.insert(piece.id) }
        else { enabledIDs.remove(piece.id) }
        if let data = try? JSONEncoder().encode(enabledIDs) {
            defaults.set(data, forKey: "board.enabledPieces")
        }
    }

    func showsInQuickOpen(_ piece: WebPiece) -> Bool {
        guard let sidebar = piece.manifest.presentation?.sidebar else { return false }
        return overrides[piece.id]?.quickOpen ?? sidebar.visibleByDefault ?? true
    }

    func setQuickOpen(_ visible: Bool, for piece: WebPiece) {
        guard let sidebar = piece.manifest.presentation?.sidebar else { return }
        var values = overrides[piece.id] ?? Overrides()
        values.quickOpen = visible == (sidebar.visibleByDefault ?? true) ? nil : visible
        save(values, for: piece)
    }

    func value(for toggle: PieceToggle, in piece: WebPiece) -> Bool {
        settingValues(for: piece).value(for: toggle)
    }

    func set(_ value: Bool, for toggle: PieceToggle, in piece: WebPiece) {
        var values = overrides[piece.id] ?? Overrides()
        var settings = settingValues(for: piece)
        settings.set(value, for: toggle)
        values.settings = settings.overrides
        save(values, for: piece)
    }

    func webSettings(for piece: WebPiece) -> [String: Bool] {
        settingValues(for: piece).resolved
    }

    func hasCustomWebSettings(for piece: WebPiece) -> Bool {
        settingValues(for: piece).hasCustomValues
    }

    func resetWebSettings(for piece: WebPiece) {
        var values = overrides[piece.id] ?? Overrides()
        values.settings.removeAll()
        save(values, for: piece)
    }

    private func save(_ values: Overrides, for piece: WebPiece) {
        overrides[piece.id] = values.isEmpty ? nil : values
        if let data = try? JSONEncoder().encode(overrides) {
            defaults.set(data, forKey: "board.pieceOverrides")
        }
    }

    private func settingValues(for piece: WebPiece) -> PieceSettingValues {
        PieceSettingValues(toggles: piece.manifest.webSettings, overrides: overrides[piece.id]?.settings ?? [:])
    }
}
