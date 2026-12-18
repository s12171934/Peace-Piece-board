import Darwin
import Foundation
import PeacePieceCore

struct WebPieceManifest: Decodable, Sendable {
    struct Platform: Decodable, Sendable {
        struct Web: Decodable, Sendable {
            let entryPoint: String
            let version: PieceVersion?
            let settings: [PieceToggle]?
            let network: [String]?
        }

        let web: Web
    }

    let schemaVersion: Int
    let id: String
    let title: String
    let version: PieceVersion
    let ios: Platform
    let presentation: PiecePresentation?

    var webVersion: PieceVersion { ios.web.version ?? version }
    var webSettings: [PieceToggle] { ios.web.settings ?? [] }
    /// Remote origins the web piece declared in `ios.web.network`; malformed entries are dropped.
    var webNetworkOrigins: [WebPieceNetworkOrigin] {
        var seen = Set<WebPieceNetworkOrigin>()
        return (ios.web.network ?? []).compactMap(WebPieceNetworkOrigin.init).filter { seen.insert($0).inserted }
    }

    var isValid: Bool {
        schemaVersion == 1
            && id.range(of: #"\A[a-z0-9][a-z0-9._-]{0,127}\z"#, options: .regularExpression) != nil
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (presentation?.isValid ?? true)
            && PiecePresentation(sidebar: nil, settings: ios.web.settings).isValid
    }
}

/// One `ios.web.network` entry: `https://<host>` or `https://*.<domain>`, any port, no path.
struct WebPieceNetworkOrigin: Hashable, Sendable {
    let host: String
    let includesSubdomains: Bool

    init?(_ declaration: String) {
        let prefix = "https://"
        guard declaration.lowercased().hasPrefix(prefix) else { return nil }
        var host = String(declaration.dropFirst(prefix.count)).lowercased()
        let wildcard = host.hasPrefix("*.")
        if wildcard { host.removeFirst(2) }
        // A declared port is accepted but not enforced: the rule allows the host on any port.
        if let colon = host.lastIndex(of: ":") {
            let port = host[host.index(after: colon)...]
            guard !port.isEmpty, port.count <= 5, port.allSatisfy(\.isASCIIDigit) else { return nil }
            host = String(host[..<colon])
        }
        let label = "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?"
        guard host.range(of: "\\A\(label)(\\.\(label))*\\z", options: .regularExpression) != nil,
              !wildcard || host.contains(".")
        else { return nil }
        self.host = host
        includesSubdomains = wildcard
    }

    var declaration: String { "https://" + (includesSubdomains ? "*." : "") + host }

    /// WebKit content-rule `url-filter` matching this origin on any port.
    var urlFilter: String {
        let escaped = host.replacingOccurrences(of: ".", with: "\\.")
        return "^https://" + (includesSubdomains ? "([a-z0-9-]+\\.)+" : "") + escaped + "(:[0-9]+)?/"
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

struct WebPiece: Identifiable, Sendable {
    let manifest: WebPieceManifest
    let folder: URL
    let repository: GitHubPieceRepository?

    var id: String { manifest.id }
    var title: String { manifest.title }
    var version: PieceVersion { manifest.webVersion }
    var icon: String { manifest.presentation?.sidebar?.icon ?? "puzzlepiece.extension" }
    var webRoot: URL { folder.appending(path: "web", directoryHint: .isDirectory) }
    var entryPoint: URL { folder.appending(path: manifest.ios.web.entryPoint, directoryHint: .notDirectory) }
    /// Changes when the installed files of the piece change, which ends its open session.
    var sessionKey: String { "\(id)|\(folder.path)|\(version)" }
}

enum WebPieceError: LocalizedError {
    case invalidManifest, invalidEntryPoint, invalidResource, versionNotHigher, replacementFailed, conflictingRepository

    var errorDescription: String? {
        switch self {
        case .invalidManifest: "iPhone 웹 피스의 piece.json 선언을 확인해 주세요."
        case .invalidEntryPoint: "웹 진입점은 web 폴더 안의 HTML 파일이어야 합니다."
        case .invalidResource: "웹 리소스는 일반 파일과 폴더로 구성해야 합니다."
        case .versionNotHigher: "이미 설치한 피스와 같거나 더 낮은 버전입니다."
        case .replacementFailed: "피스 설치 폴더를 교체하지 못했습니다."
        case .conflictingRepository: "이 피스 ID를 사용하는 다른 GitHub 저장소가 이미 설치되어 있습니다."
        }
    }
}

struct WebPieceLibrary: Sendable {
    private static let manifestName = "piece.json"
    private static let resourceKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "Pieces", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    func packages(in directory: URL) -> [WebPiece] {
        let folders = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: .skipsHiddenFiles
        )
        return (folders ?? []).compactMap { try? readPackage(at: $0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func installed() -> [WebPiece] {
        packages(in: directory).filter { $0.folder.lastPathComponent == $0.id }
    }

    func install(from source: URL, repository: GitHubPieceRepository) throws -> WebPiece {
        let files = FileManager.default
        let incoming = try readPackage(at: source)
        try validateResources(in: incoming.webRoot)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let staging = directory.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        try files.copyItem(at: source.appending(path: Self.manifestName), to: staging.appending(path: Self.manifestName))
        try files.copyItem(at: incoming.webRoot, to: staging.appending(path: "web", directoryHint: .isDirectory))
        try JSONEncoder().encode(repository).write(to: staging.appending(path: "repository.json"))

        let staged = try readPackage(at: staging)
        try validateResources(in: staged.webRoot)
        let destination = directory.appending(path: staged.id, directoryHint: .isDirectory)
        if files.fileExists(atPath: destination.path) {
            let current = try readPackage(at: destination)
            if let origin = current.repository, origin != repository { throw WebPieceError.conflictingRepository }
            guard staged.version > current.version else { throw WebPieceError.versionNotHigher }
            guard renamex_np(staging.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
                throw WebPieceError.replacementFailed
            }
        } else {
            try files.moveItem(at: staging, to: destination)
        }
        return WebPiece(manifest: staged.manifest, folder: destination, repository: repository)
    }

    func remove(_ piece: WebPiece) throws {
        try FileManager.default.removeItem(at: piece.folder)
    }

    private func readPackage(at folder: URL) throws -> WebPiece {
        let folderValues = try folder.resourceValues(forKeys: Self.resourceKeys)
        guard folderValues.isDirectory == true, folderValues.isSymbolicLink == false else {
            throw WebPieceError.invalidResource
        }

        let manifestURL = folder.appending(path: Self.manifestName, directoryHint: .notDirectory)
        let values = try? manifestURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values?.isRegularFile == true, values?.isSymbolicLink == false,
              let byteCount = values?.fileSize, (1...65_536).contains(byteCount),
              let manifest = try? JSONDecoder().decode(WebPieceManifest.self, from: Data(contentsOf: manifestURL)),
              manifest.isValid else { throw WebPieceError.invalidManifest }

        guard let parts = manifest.webEntryComponents
        else { throw WebPieceError.invalidEntryPoint }

        var location = folder
        for (index, part) in parts.enumerated() {
            let isFile = index == parts.count - 1
            location = location.appending(path: String(part), directoryHint: isFile ? .notDirectory : .isDirectory)
            guard let info = try? location.resourceValues(forKeys: Self.resourceKeys),
                  info.isSymbolicLink == false,
                  isFile ? info.isRegularFile == true : info.isDirectory == true
            else { throw WebPieceError.invalidEntryPoint }
        }
        let origin = try? JSONDecoder().decode(
            GitHubPieceRepository.self,
            from: Data(contentsOf: folder.appending(path: "repository.json"))
        )
        return WebPiece(manifest: manifest, folder: folder, repository: origin)
    }

    private func validateResources(in root: URL) throws {
        var enumerationError: (any Error)?
        guard let resources = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: Array(Self.resourceKeys),
            errorHandler: { _, error in
                enumerationError = error
                return false
            }
        ) else { throw WebPieceError.invalidResource }
        for case let url as URL in resources {
            let values = try url.resourceValues(forKeys: Self.resourceKeys)
            guard values.isSymbolicLink == false,
                  values.isDirectory == true || values.isRegularFile == true
            else { throw WebPieceError.invalidResource }
        }
        if let enumerationError { throw enumerationError }
    }
}

extension WebPieceManifest {
    var webEntryComponents: [String]? {
        let path = ios.web.entryPoint
        guard let parts = Self.relativeComponents(path), parts.first == "web", parts.count >= 2,
              URL(fileURLWithPath: path).pathExtension.lowercased() == "html"
        else { return nil }
        return parts
    }

    static func relativeComponents(_ path: String) -> [String]? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              !path.contains("\\"),
              !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        return parts
    }
}
