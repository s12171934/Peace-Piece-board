import Foundation

struct PieceSidebar: Codable, Equatable, Sendable {
    let icon: String?
    let visibleByDefault: Bool?
}

struct PieceToggle: Codable, Equatable, Identifiable, Sendable {
    let key: String
    let title: String
    let defaultValue: Bool

    var id: String { key }

    var isValid: Bool {
        !key.isEmpty && key.utf8.count <= 255 && key != "." && key != ".."
            && !key.contains(where: { "/\\:\0".contains($0) })
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct PiecePresentation: Codable, Equatable, Sendable {
    let sidebar: PieceSidebar?
    let settings: [PieceToggle]?

    static let empty = PiecePresentation(sidebar: nil, settings: nil)

    var toggles: [PieceToggle] { settings ?? [] }

    var isValid: Bool {
        toggles.allSatisfy(\.isValid) && Set(toggles.map { $0.key.lowercased() }).count == toggles.count
    }
}

struct PieceConfiguration {
    let presentation: PiecePresentation
    var values: [String: Bool]
}

extension PieceInstaller {
    func configuration(for piece: InstalledPiece) -> PieceConfiguration {
        let presentation = piece.revision.manifest.presentation ?? localPresentation(for: piece) ?? .empty
        let directory = settingsDirectory(for: piece)
        let values = presentation.toggles.map { toggle in
            let url = directory.appending(path: toggle.key, directoryHint: .notDirectory)
            let stored = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let value: Bool
            switch stored {
            case "true": value = true
            case "false": value = false
            default: value = toggle.defaultValue
            }
            return (toggle.key, value)
        }
        return PieceConfiguration(presentation: presentation, values: Dictionary(uniqueKeysWithValues: values))
    }

    func write(_ value: Bool, for toggle: PieceToggle, in piece: InstalledPiece) throws {
        let directory = settingsDirectory(for: piece)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data((value ? "true" : "false").utf8)
            .write(to: directory.appending(path: toggle.key, directoryHint: .notDirectory), options: .atomic)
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
