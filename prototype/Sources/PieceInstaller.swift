import Darwin
import Foundation

struct PieceManifest: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let id: String
    let title: String
    let entryPoint: String
    var version: PieceVersion?
    let runtimeBuild: PieceSourceBuild?
    let presentation: PiecePresentation?

    var isValid: Bool {
        schemaVersion == 1
            && id.range(of: #"\A[a-z0-9][a-z0-9._-]{0,127}\z"#, options: .regularExpression) != nil
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && entryPoint != "piece.json"
            && Self.isRelativeFile(entryPoint)
            && (runtimeBuild.map { Self.isRelativeFile($0.manifestPath) && $0.manifestPath.split(separator: "/").last == "Cargo.toml" } ?? true)
            && (presentation?.isValid ?? true)
    }

    var versionLabel: String { version.map { "버전 \($0)" } ?? "버전 미지정" }

    private static func isRelativeFile(_ filename: String) -> Bool {
        let path = filename.split(separator: "/", omittingEmptySubsequences: false)
        return !filename.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && !path.isEmpty && path.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}

struct PieceRevision: Codable, Equatable, Sendable {
    let manifest: PieceManifest
    let branch: String
    let commit: String

    var head: PieceHead { PieceHead(branch: branch, commit: commit) }
}

struct PieceHead: Equatable, Sendable {
    let branch: String
    let commit: String
}

struct InstalledPiece: Codable, Equatable, Identifiable, Sendable {
    let repositoryID: URL
    let repositoryURL: URL?
    let revision: PieceRevision

    var id: String { revision.manifest.id }
    var updateBaseline: PieceVersion { revision.manifest.version ?? .zero }
}

enum PieceInstallError: LocalizedError {
    case repositoryUnavailable, missingDefaultBranch, missingManifest, invalidManifest
    case missingEntryPoint, missingBuildManifest, missingSourceBuild, revisionChanged, conflictingID, archiveFailed, installationFailed
    case updateIDChanged, versionNotHigher, invalidRuntime, installationChanged, updateFailed, removalFailed

    var errorDescription: String? {
        switch self {
        case .repositoryUnavailable: "Git 저장소를 읽을 수 없습니다. 주소와 접근 권한을 확인하세요."
        case .missingDefaultBranch: "저장소의 기본 브랜치와 커밋을 확인할 수 없습니다."
        case .missingManifest: "기본 브랜치의 루트에 piece.json 파일이 필요합니다."
        case .invalidManifest: "piece.json 형식이 올바르지 않습니다. 모듈 선언을 확인하세요."
        case .missingEntryPoint: "piece.json에 지정한 진입 파일이 기본 브랜치에 없습니다."
        case .missingBuildManifest: "piece.json에 지정한 Cargo.toml이 기본 브랜치에 없습니다."
        case .missingSourceBuild: "piece.json에 소스 빌드 설정(runtimeBuild)이 필요합니다."
        case .revisionChanged: "검증 후 기본 브랜치가 변경됐습니다. 다시 검증하세요."
        case .conflictingID: "같은 ID의 피스가 이미 설치되어 있습니다."
        case .archiveFailed: "검증한 커밋의 설치 파일을 만들 수 없습니다."
        case .installationFailed: "이 Mac에 피스를 저장할 수 없습니다."
        case .updateIDChanged: "새 버전의 피스 ID가 변경됐습니다. 새 피스로 설치해 주세요."
        case .versionNotHigher: "업데이트하려면 설치한 버전보다 높은 버전이 필요합니다."
        case .invalidRuntime: "빌드한 실행 파일의 서명 또는 실행 인터페이스를 확인할 수 없습니다."
        case .installationChanged: "설치된 피스가 이미 변경됐습니다. 다시 확인하세요."
        case .updateFailed: "새 버전으로 교체할 수 없어 현재 버전을 유지합니다."
        case .removalFailed: "설치한 피스를 제거할 수 없습니다."
        }
    }
}

struct PieceInstaller: Sendable {
    private static let manifestName = "piece.json"
    private static let archiveName = "source.tar"
    private static let recordName = "installation.json"
    private static let runtimeName = "piece-runtime.dylib"
    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "peace piece/Pieces", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    func installedPieces() -> [InstalledPiece] {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        return folders.compactMap { installedPiece(in: $0) }.sorted { $0.id < $1.id }
    }

    private func installedPiece(in folder: URL) -> InstalledPiece? {
        let archive = folder.appending(path: Self.archiveName)
        guard let data = try? Data(contentsOf: folder.appending(path: Self.recordName)),
              let piece = try? JSONDecoder().decode(InstalledPiece.self, from: data),
              piece.revision.manifest.isValid, piece.id == folder.lastPathComponent,
              FileManager.default.fileExists(atPath: archive.path)
        else { return nil }
        // Older installation records may have omitted a version present in their source archive.
        guard piece.revision.manifest.version == nil,
              let snapshot = try? run("/usr/bin/tar", ["-xOf", archive.path, "--", Self.manifestName],
                                      in: folder, onFailure: .invalidManifest),
              let original = try? JSONDecoder().decode(PieceManifest.self, from: snapshot),
              original.id == piece.id, let version = original.version else { return piece }
        var manifest = piece.revision.manifest
        manifest.version = version
        let revision = PieceRevision(manifest: manifest, branch: piece.revision.branch, commit: piece.revision.commit)
        return InstalledPiece(repositoryID: piece.repositoryID, repositoryURL: piece.repositoryURL, revision: revision)
    }

    func verify(_ piece: RegisteredPiece, requiresBuild: Bool = true) throws -> PieceRevision {
        try withVerifiedRepository(piece) { _, revision in
            if requiresBuild && revision.manifest.runtimeBuild == nil { throw PieceInstallError.missingSourceBuild }
            return revision
        }
    }

    func remoteHead(for piece: RegisteredPiece) throws -> PieceHead {
        let result = try gitText(["ls-remote", "--symref", "--", piece.repositoryURL.absoluteString, "HEAD"],
                                 in: FileManager.default.temporaryDirectory, onFailure: .repositoryUnavailable)
        let refs = result.split(whereSeparator: \.isNewline).compactMap { line -> Substring? in
            let fields = line.split(separator: "\t")
            return fields.count == 2 && fields[1] == "HEAD" ? fields[0] : nil
        }
        let prefix = "ref: refs/heads/"
        guard let ref = refs.first(where: { $0.hasPrefix(prefix) && $0.count > prefix.count }),
              let commit = refs.first(where: { Self.isCommit(String($0)) }) else { throw PieceInstallError.missingDefaultBranch }
        return PieceHead(branch: String(ref.dropFirst(prefix.count)), commit: String(commit))
    }

    func runtimeLocation(for piece: InstalledPiece) -> (library: URL, data: URL)? {
        guard piece.revision.manifest.isValid, Self.isCommit(piece.revision.commit)
        else { return nil }
        let folder = directory.appending(path: piece.id, directoryHint: .isDirectory)
        let runtime = Self.runtimeDirectory(in: folder, commit: piece.revision.commit)
        let library = runtime.appending(path: Self.runtimeName, directoryHint: .notDirectory)
        guard let values = try? library.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false else { return nil }
        return (library, dataDirectory(for: piece))
    }

    func dataDirectory(for piece: InstalledPiece) -> URL {
        directory.deletingLastPathComponent().appending(path: "Piece Data", directoryHint: .isDirectory)
            .appending(path: piece.id, directoryHint: .isDirectory)
    }

    func install(_ piece: RegisteredPiece, verified revision: PieceRevision) throws -> InstalledPiece {
        try withVerifiedRepository(piece) { repository, current in
            guard revision == current else { throw PieceInstallError.revisionChanged }
            let installed = InstalledPiece(repositoryID: piece.id, repositoryURL: piece.repositoryURL, revision: current)
            try withPreparedInstallation(installed, repository: repository) { staging, destination in
                guard renamex_np(staging.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
                    if errno == EEXIST { throw PieceInstallError.conflictingID }
                    throw PieceInstallError.installationFailed
                }
            }
            return installed
        }
    }

    func update(_ installed: InstalledPiece, from repository: RegisteredPiece, verified: PieceRevision) throws -> InstalledPiece {
        guard installed.repositoryID == repository.id else { throw PieceInstallError.installationChanged }
        return try withVerifiedRepository(repository) { checkout, current in
            guard current == verified else { throw PieceInstallError.revisionChanged }
            guard current.manifest.id == installed.id else { throw PieceInstallError.updateIDChanged }
            guard let version = current.manifest.version, version > installed.updateBaseline else { throw PieceInstallError.versionNotHigher }
            let replacement = InstalledPiece(repositoryID: repository.id, repositoryURL: repository.repositoryURL, revision: current)
            try withPreparedInstallation(replacement, repository: checkout) { staging, destination in
                try withCurrentInstallation(installed, onFailure: .updateFailed) { _ in
                    guard renamex_np(staging.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
                        throw PieceInstallError.updateFailed
                    }
                }
            }
            return replacement
        }
    }

    func uninstall(_ piece: InstalledPiece) throws {
        let removed = directory.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        try withCurrentInstallation(piece, onFailure: .removalFailed) { folder in
            guard renamex_np(folder.path, removed.path, UInt32(RENAME_EXCL)) == 0 else { throw PieceInstallError.removalFailed }
        }
        try? FileManager.default.removeItem(at: removed)
    }

    private func withCurrentInstallation(_ piece: InstalledPiece, onFailure: PieceInstallError, perform: (URL) throws -> Void) throws {
        guard piece.revision.manifest.isValid else { throw PieceInstallError.installationChanged }
        let lock = directory.appending(path: ".\(piece.id).lock")
        let fd = open(lock.path, O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_WRONLY, mode_t(0o600))
        guard fd >= 0 else { throw onFailure }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw onFailure }
        let folder = directory.appending(path: piece.id, directoryHint: .isDirectory)
        guard installedPiece(in: folder) == piece else { throw PieceInstallError.installationChanged }
        try perform(folder)
    }

    private static func isCommit(_ value: String) -> Bool {
        value.range(of: #"\A([0-9a-f]{40}|[0-9a-f]{64})\z"#, options: .regularExpression) != nil
    }

    private func withPreparedInstallation(
        _ piece: InstalledPiece, repository: URL, publish: (URL, URL) throws -> Void
    ) throws {
        guard let sourceBuild = piece.revision.manifest.runtimeBuild else { throw PieceInstallError.missingSourceBuild }
        let files = FileManager.default
        let destination = directory.appending(path: piece.id, directoryHint: .isDirectory)
        let staging = directory.appending(path: ".\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch { throw PieceInstallError.installationFailed }
        defer { try? files.removeItem(at: staging) }

        let revision = piece.revision
        let archive = staging.appending(path: Self.archiveName)
        _ = try git(["archive", "--format=tar", "--output=\(archive.path)", revision.commit],
                    in: repository, onFailure: .archiveFailed)
        _ = try run("/usr/bin/tar", ["-tf", archive.path, "--", Self.manifestName, revision.manifest.entryPoint],
                    in: staging, onFailure: .archiveFailed)
        let runtime = Self.runtimeDirectory(in: staging, commit: revision.commit).appending(path: Self.runtimeName)
        try sourceBuild.build(from: archive, in: staging, to: runtime)
        try verifyRuntime(runtime, in: staging)
        do {
            let data = try JSONEncoder().encode(piece)
            try data.write(to: staging.appending(path: Self.recordName), options: .atomic)
        } catch { throw PieceInstallError.installationFailed }
        try publish(staging, destination)
    }

    private func verifyRuntime(_ runtime: URL, in staging: URL) throws {
        _ = try run("/usr/bin/codesign", ["--verify", "--strict", runtime.path], in: staging, onFailure: .invalidRuntime)
        let data = try run("/usr/bin/nm", ["-arch", "arm64", "-gU", runtime.path], in: staging, onFailure: .invalidRuntime)
        let symbols = Set(String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            .compactMap { $0.split(whereSeparator: \.isWhitespace).last.map(String.init) })
        guard ["version", "id", "start", "view", "stop"].allSatisfy({ symbols.contains("_peace_piece_runtime_\($0)") }) else {
            throw PieceInstallError.invalidRuntime
        }
    }

    private static func runtimeDirectory(in folder: URL, commit: String) -> URL {
        folder.appending(path: "runtime", directoryHint: .isDirectory)
            .appending(path: commit, directoryHint: .isDirectory)
    }

    private func withVerifiedRepository<Result>(
        _ piece: RegisteredPiece, use: (URL, PieceRevision) throws -> Result
    ) throws -> Result {
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: "peace-piece-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try files.createDirectory(at: work, withIntermediateDirectories: false)
        } catch {
            throw PieceInstallError.installationFailed
        }
        defer { try? files.removeItem(at: work) }

        let repository = work.appending(path: "repository", directoryHint: .isDirectory)
        _ = try git(["clone", "--bare", "--single-branch", "--depth=1", "--no-tags", "--template=", "--",
                     piece.repositoryURL.absoluteString, repository.path], in: work, onFailure: .repositoryUnavailable)
        let branchRef = try gitText(["symbolic-ref", "HEAD"], in: repository, onFailure: .missingDefaultBranch)
        let prefix = "refs/heads/"
        guard branchRef.hasPrefix(prefix), branchRef.count > prefix.count else { throw PieceInstallError.missingDefaultBranch }
        let branch = String(branchRef.dropFirst(prefix.count))
        let commit = try gitText(["rev-parse", "--verify", "HEAD^{commit}"], in: repository, onFailure: .missingDefaultBranch)

        guard try hasRegularFile(Self.manifestName, at: commit, in: repository) else { throw PieceInstallError.missingManifest }
        let manifestObject = "\(commit):\(Self.manifestName)"
        let size = try gitText(["cat-file", "-s", manifestObject], in: repository, onFailure: .invalidManifest)
        guard let byteCount = Int(size), (1...65_536).contains(byteCount) else { throw PieceInstallError.invalidManifest }
        let data = try git(["cat-file", "blob", manifestObject], in: repository, onFailure: .invalidManifest)
        guard let manifest = try? JSONDecoder().decode(PieceManifest.self, from: data), manifest.isValid else {
            throw PieceInstallError.invalidManifest
        }
        guard try hasRegularFile(manifest.entryPoint, at: commit, in: repository) else { throw PieceInstallError.missingEntryPoint }
        if let sourceBuild = manifest.runtimeBuild, try !hasRegularFile(sourceBuild.manifestPath, at: commit, in: repository) {
            throw PieceInstallError.missingBuildManifest
        }

        return try use(repository, PieceRevision(manifest: manifest, branch: branch, commit: commit))
    }

    private func hasRegularFile(_ path: String, at commit: String, in repository: URL) throws -> Bool {
        let data = try git(["ls-tree", "-z", "--full-tree", commit, "--", path], in: repository, onFailure: .repositoryUnavailable)
        let entry = String(decoding: data, as: UTF8.self)
        return (entry.hasPrefix("100644 blob ") || entry.hasPrefix("100755 blob ")) && entry.hasSuffix("\t\(path)\0")
    }

    private func gitText(_ arguments: [String], in directory: URL, onFailure: PieceInstallError) throws -> String {
        String(decoding: try git(arguments, in: directory, onFailure: onFailure), as: UTF8.self)
            .trimmingCharacters(in: .newlines)
    }

    private func git(_ arguments: [String], in directory: URL, onFailure: PieceInstallError) throws -> Data {
        try run("/usr/bin/git", ["--literal-pathspecs", "-c", "protocol.allow=never", "-c", "protocol.http.allow=always",
                                "-c", "protocol.https.allow=always", "-c", "core.hooksPath=/dev/null",
                                "-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=30"] + arguments,
                in: directory, onFailure: onFailure)
    }

    private func run(_ executable: String, _ arguments: [String], in directory: URL, onFailure: PieceInstallError) throws -> Data {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                               "GIT_TERMINAL_PROMPT": "0", "GIT_ASKPASS": "/usr/bin/false"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw onFailure }
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw onFailure }
        return result
    }
}
