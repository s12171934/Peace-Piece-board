import Foundation
import PeacePieceCore

struct PieceConfiguration {
    let presentation: PiecePresentation
    var settings: PieceSettingValues
}

extension PieceInstaller {
    func configuration(for piece: InstalledPiece) -> PieceConfiguration {
        let presentation = piece.revision.manifest.presentation ?? localPresentation(for: piece) ?? .empty
        let directory = settingsDirectory(for: piece)
        let values = presentation.toggles.compactMap { toggle -> (String, Bool)? in
            let url = directory.appending(path: toggle.key, directoryHint: .notDirectory)
            let stored = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            switch stored {
            case "true": return (toggle.key, true)
            case "false": return (toggle.key, false)
            default: return nil
            }
        }
        return PieceConfiguration(
            presentation: presentation,
            settings: PieceSettingValues(toggles: presentation.toggles, overrides: Dictionary(uniqueKeysWithValues: values))
        )
    }

    func write(_ value: Bool, for toggle: PieceToggle, in piece: InstalledPiece) throws {
        let directory = settingsDirectory(for: piece)
        let file = directory.appending(path: toggle.key, directoryHint: .notDirectory)
        if value == toggle.defaultValue {
            do { try FileManager.default.removeItem(at: file) }
            catch let error as CocoaError where error.code == .fileNoSuchFile {}
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data((value ? "true" : "false").utf8).write(to: file, options: .atomic)
    }

    private func localPresentation(for piece: InstalledPiece) -> PiecePresentation? {
        guard let runtime = runtimeLocation(for: piece) else { return nil }
        let url = runtime.library.deletingLastPathComponent().appending(path: "presentation.json")
        guard let data = try? Data(contentsOf: url),
              let presentation = try? JSONDecoder().decode(PiecePresentation.self, from: data),
              presentation.isValid else { return nil }
        return presentation
    }

    private func settingsDirectory(for piece: InstalledPiece) -> URL {
        dataDirectory(for: piece).appending(path: "settings/modules", directoryHint: .isDirectory)
            .appending(path: piece.id, directoryHint: .isDirectory)
    }
}
