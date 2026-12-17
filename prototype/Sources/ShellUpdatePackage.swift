import AppKit
import CryptoKit
import Darwin
import Foundation
import PeacePieceCore
import Security

struct ShellRelease: Sendable {
    static let assetName = "peace-piece-macos-arm64.zip"
    static let maximumBytes = 128 * 1024 * 1024
    private static let repository = "s12171934/Peace-Piece-board"

    let version: PieceVersion
    let url: URL
    let bytes: Int
    let digest: String

    private struct PublishedRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int
            let browserDownloadUrl: URL
            let digest: String?
        }

        let tagName: String
        let draft: Bool
        let assets: [Asset]

        var version: PieceVersion? {
            guard tagName.first == "v", !draft else { return nil }
            return PieceVersion(String(tagName.dropFirst()))
        }
    }

    static func newer(than installed: PieceVersion) async throws -> ShellRelease? {
        let url = URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=30")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == url.host, http.url?.scheme == "https" else { throw ShellUpdateError.feed }
        return try decode(data, newerThan: installed)
    }

    static func decode(_ data: Data, newerThan installed: PieceVersion) throws -> ShellRelease? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let releases = try decoder.decode([PublishedRelease].self, from: data)
        let candidates = releases.compactMap { release -> (PieceVersion, PublishedRelease)? in
            guard let version = release.version, version > installed else { return nil }
            return (version, release)
        }
        let descending = candidates.sorted { $0.0 > $1.0 }
        for (version, release) in descending {
            let expected = "https://github.com/\(repository)/releases/download/v\(version)/\(assetName)"
            guard let asset = release.assets.first(where: { $0.name == assetName }),
                  asset.browserDownloadUrl.absoluteString == expected, (1...maximumBytes).contains(asset.size),
                  let digest = asset.digest?.lowercased(),
                  digest.range(of: #"\Asha256:[0-9a-f]{64}\z"#, options: .regularExpression) != nil
            else { continue }
            return ShellRelease(version: version, url: asset.browserDownloadUrl, bytes: asset.size, digest: digest)
        }
        if let (version, _) = descending.first { throw ShellUpdateError.missingAsset(version) }
        return nil
    }
}

enum ShellUpdateError: LocalizedError {
    case feed, missingAsset(PieceVersion), download, integrity, installationLocation, invalidBundle, apply

    var errorDescription: String? {
        switch self {
        case .feed: "GitHub에서 보드 릴리스 목록을 읽을 수 없습니다."
        case .missingAsset(let version): "보드 \(version)의 검증 가능한 macOS 패키지가 아직 없습니다."
        case .download: "보드 업데이트를 내려받을 수 없습니다."
        case .integrity: "다운로드한 업데이트의 크기 또는 SHA-256이 일치하지 않습니다."
        case .installationLocation: "이 위치의 보드 앱을 교체할 수 없습니다."
        case .invalidBundle: "보드 앱의 구성, 버전 또는 서명을 확인할 수 없습니다."
        case .apply: "보드 업데이트를 설치할 수 없습니다."
        }
    }
}

struct ShellUpdatePackage: Sendable {
    static let identifier = "dev.macmoduleshell.prototype"
    static let folderPrefix = ".peace-piece-update-"
    static let applyArgument = "--apply-shell-update"

    let directory: URL
    let version: PieceVersion

    private var bundle: URL { directory.appending(path: "piece.app", directoryHint: .isDirectory) }

    static func stage(_ release: ShellRelease, for installed: URL) async throws -> ShellUpdatePackage {
        let parent = installed.deletingLastPathComponent()
        let files = FileManager.default
        guard isDirectory(installed), files.isWritableFile(atPath: parent.path) else {
            throw ShellUpdateError.installationLocation
        }
        let directory = parent.appending(path: folderPrefix + UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let package = ShellUpdatePackage(directory: directory, version: release.version)
        var complete = false
        defer { if !complete { package.discard() } }

        let archive = directory.appending(path: "update.zip")
        let responseCode = try run("/usr/bin/curl", [
            "--disable", "--silent", "--location", "--proto", "=https", "--proto-redir", "=https",
            "--connect-timeout", "20", "--max-time", "180", "--max-filesize", String(release.bytes),
            "--output", archive.path, "--write-out", "%{http_code}", "--", release.url.absoluteString
        ], failure: .download)
        try Task.checkCancellation()
        guard responseCode == "200" else { throw ShellUpdateError.download }
        try package.unpack(archive, release: release)
        try files.removeItem(at: archive)
        try Task.checkCancellation()
        complete = true
        return package
    }

    func unpack(_ archive: URL, release: ShellRelease) throws {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        guard data.count == release.bytes else { throw ShellUpdateError.integrity }
        let digest = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == release.digest else { throw ShellUpdateError.integrity }

        let listing = try Self.run("/usr/bin/tar", ["-tf", archive.path], failure: .invalidBundle)
        let entries = listing.split(whereSeparator: \.isNewline)
        guard !entries.isEmpty, entries.allSatisfy({ path in
            let parts = path.split(separator: "/")
            return !path.hasPrefix("/") && parts.first == "piece.app"
                && parts.allSatisfy { $0 != "." && $0 != ".." }
        }) else { throw ShellUpdateError.invalidBundle }
        _ = try Self.run("/usr/bin/tar", ["-xf", archive.path, "-C", directory.path], failure: .invalidBundle)
        try validate()
    }

    func launchHelper(restart: Bool) throws {
        guard let executable = Bundle.main.executableURL else { throw ShellUpdateError.apply }
        let process = Process()
        process.executableURL = executable
        process.arguments = [
            Self.applyArgument, String(ProcessInfo.processInfo.processIdentifier),
            directory.lastPathComponent, version.description, restart ? "restart" : "quit"
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw ShellUpdateError.apply }
    }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func apply(_ arguments: [String], installed: URL) throws {
        guard arguments.count == 5, let pid = Int32(arguments[1]), pid > 1,
              arguments[2].hasPrefix(folderPrefix),
              UUID(uuidString: String(arguments[2].dropFirst(folderPrefix.count))) != nil,
              let version = PieceVersion(arguments[3]),
              arguments[4] == "restart" || arguments[4] == "quit"
        else { throw ShellUpdateError.apply }

        let parent = installed.deletingLastPathComponent()
        let directory = parent.appending(path: arguments[2], directoryHint: .isDirectory)
        let package = ShellUpdatePackage(directory: directory, version: version)
        guard isDirectory(directory), isDirectory(installed) else { throw ShellUpdateError.invalidBundle }
        var cleanup = true
        defer { if cleanup { package.discard() } }

        let deadline = Date().addingTimeInterval(30)
        while kill(pid, 0) == 0 {
            guard Date() < deadline else { throw ShellUpdateError.apply }
            Thread.sleep(forTimeInterval: 0.1)
        }
        guard errno == ESRCH else { throw ShellUpdateError.apply }

        try package.validate()
        let current = try metadata(at: installed)
        guard current < version,
              !NSRunningApplication.runningApplications(withBundleIdentifier: identifier).contains(where: {
                  !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == installed.resolvingSymlinksInPath().path
              })
        else { throw ShellUpdateError.apply }
        guard renamex_np(package.bundle.path, installed.path, UInt32(RENAME_SWAP)) == 0 else {
            throw ShellUpdateError.apply
        }
        if arguments[4] == "restart" {
            do {
                _ = try run("/usr/bin/open", [installed.path], failure: .apply)
            } catch {
                if renamex_np(package.bundle.path, installed.path, UInt32(RENAME_SWAP)) != 0 {
                    // Keep the previous bundle available if the rollback cannot exchange the paths.
                    cleanup = false
                    throw ShellUpdateError.apply
                }
                throw error
            }
        }
    }

    private func validate() throws {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        var enumerationFailed = false
        guard Self.isDirectory(bundle),
              let contents = FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: Array(keys), errorHandler: { _, _ in
                  enumerationFailed = true
                  return false
              }) else { throw ShellUpdateError.invalidBundle }
        for case let path as URL in contents {
            let values = try path.resourceValues(forKeys: keys)
            guard values.isSymbolicLink == false, values.isDirectory == true || values.isRegularFile == true else {
                throw ShellUpdateError.invalidBundle
            }
        }
        guard !enumerationFailed, try Self.metadata(at: bundle) == version else { throw ShellUpdateError.invalidBundle }
        let executable = bundle.appending(path: "Contents/MacOS/piece")
        let architecture = try Self.run("/usr/bin/lipo", ["-archs", executable.path], failure: .invalidBundle)
        guard architecture.split(whereSeparator: \.isWhitespace).contains("arm64") else { throw ShellUpdateError.invalidBundle }
        _ = try Self.run("/usr/bin/codesign", [
            "--verify", "--strict", "--deep", "-R=\(Self.updateRequirement)", bundle.path
        ], failure: .invalidBundle)
    }

    /// A board signed with a Developer ID only accepts updates signed by the same team, so a
    /// bundle that merely reuses the identifier cannot replace it. An ad hoc build keeps the
    /// identifier check, which lets it move to the first Developer ID release.
    static let updateRequirement: String = {
        let identity = "identifier \"\(identifier)\""
        guard let team = runningTeamIdentifier() else { return identity }
        return identity + " and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }()

    private static func runningTeamIdentifier() -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var information: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
                == errSecSuccess,
              let team = (information as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              team.range(of: #"\A[A-Z0-9]{10}\z"#, options: .regularExpression) != nil
        else { return nil }
        return team
    }

    private static func metadata(at bundle: URL) throws -> PieceVersion {
        let url = bundle.appending(path: "Contents/Info.plist")
        let data = try Data(contentsOf: url)
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == identifier,
              info["CFBundlePackageType"] as? String == "APPL",
              info["CFBundleExecutable"] as? String == "piece",
              let value = info["CFBundleShortVersionString"] as? String,
              let version = PieceVersion(value)
        else { throw ShellUpdateError.invalidBundle }
        return version
    }

    private static func isDirectory(_ folder: URL) -> Bool {
        guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private static func run(_ tool: String, _ arguments: [String], failure: ShellUpdateError) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw failure }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw failure }
        return String(decoding: data, as: UTF8.self)
    }
}
