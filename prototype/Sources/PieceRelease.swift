import CryptoKit
import Foundation
import PeacePieceCore

/// A runtime the module repository builds itself and publishes as a GitHub release asset.
/// The release tag is `v<version>` for the `version` declared in the same `piece.json`.
struct PieceReleaseDownload: Codable, Equatable, Sendable {
    static let maximumBytes = 128 * 1024 * 1024

    let asset: String

    var isValid: Bool {
        asset.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._-]{0,127}\.dylib\z"#, options: .regularExpression) != nil
    }

    static func tag(for version: PieceVersion) -> String { "v\(version)" }

    func download(repository: URL, version: PieceVersion, token: String?, in staging: URL, to runtime: URL) throws {
        guard let github = GitHubPieceRepository(repository.absoluteString) else { throw ReleaseError.unsupportedHost }
        let api = URL(string: "https://api.github.com")!.appending(path: "repos/\(github.id)/releases")
        let tag = Self.tag(for: version)
        let metadata = staging.appending(path: "release.json")
        defer { try? FileManager.default.removeItem(at: metadata) }
        guard try fetch(api.appending(path: "tags/\(tag)"), to: metadata, in: staging,
                        accept: "application/vnd.github+json", token: token, maximumBytes: 1 << 20) else {
            throw ReleaseError.missingRelease(tag)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let release = try? decoder.decode(Release.self, from: Data(contentsOf: metadata)) else {
            throw ReleaseError.missingRelease(tag)
        }
        guard !release.draft, let entry = release.assets.first(where: { $0.name == asset }) else {
            throw ReleaseError.missingAsset(tag, asset)
        }
        guard entry.size > 0, entry.size <= Self.maximumBytes else {
            throw ReleaseError.invalidAsset(asset)
        }
        let source: URL
        if token != nil {
            guard let id = entry.id, id > 0 else { throw ReleaseError.invalidAsset(asset) }
            source = api.appending(path: "assets/\(id)")
        } else {
            guard let publicURL = URL(string: entry.browserDownloadUrl), publicURL.scheme == "https" else {
                throw ReleaseError.invalidAsset(asset)
            }
            source = publicURL
        }

        try FileManager.default.createDirectory(at: runtime.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard try fetch(source, to: runtime, in: staging, accept: "application/octet-stream", token: token,
                        maximumBytes: Self.maximumBytes) else {
            throw ReleaseError.missingAsset(tag, asset)
        }
        let data = try Data(contentsOf: runtime, options: .mappedIfSafe)
        guard data.count == entry.size else { throw ReleaseError.invalidAsset(asset) }
        // GitHub records a SHA-256 digest for release assets; older releases may not carry one.
        if let digest = entry.digest {
            let actual = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest.lowercased() == actual else { throw ReleaseError.invalidAsset(asset) }
        }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", runtime.path], in: staging)
    }

    private struct Release: Decodable {
        let draft: Bool
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let id: Int?
        let name: String
        let size: Int
        let browserDownloadUrl: String
        let digest: String?
    }

    enum ReleaseError: LocalizedError {
        case unsupportedHost, missingRelease(String), missingAsset(String, String), invalidAsset(String), failed

        var errorDescription: String? {
            switch self {
            case .unsupportedHost: "릴리스 실행 파일은 github.com 저장소에서만 받을 수 있습니다."
            case let .missingRelease(tag): "릴리스 \(tag)를 찾을 수 없습니다."
            case let .missingAsset(tag, asset): "릴리스 \(tag)에 \(asset) 파일이 없습니다."
            case let .invalidAsset(asset): "릴리스 파일 \(asset)의 크기 또는 체크섬이 맞지 않습니다."
            case .failed: "릴리스 실행 파일을 받을 수 없습니다."
            }
        }
    }

    /// Returns false for HTTP 404 so callers can report a missing release; throws for other failures.
    private func fetch(
        _ url: URL, to file: URL, in directory: URL, accept: String, token: String?, maximumBytes: Int
    ) throws -> Bool {
        let process = Process()
        let output = Pipe()
        let input = token.map { _ in Pipe() }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        var arguments = ["--disable", "--silent", "--show-error", "--location", "--proto", "=https", "--proto-redir", "=https",
                             "--connect-timeout", "20", "--max-time", "300", "--max-filesize", String(maximumBytes),
                             "--header", "Accept: \(accept)", "--header", "X-GitHub-Api-Version: 2022-11-28",
                             "--user-agent", "peace-piece-board", "--output", file.path, "--write-out", "%{http_code}"]
        if input != nil {
            guard url.host == "api.github.com" else { throw ReleaseError.unsupportedHost }
            arguments += ["--header", "@-"]
        }
        process.arguments = arguments + ["--", url.absoluteString]
        process.currentDirectoryURL = directory
        process.environment = ["PATH": "/usr/bin:/bin"]
        if let input { process.standardInput = input }
        else { process.standardInput = FileHandle.nullDevice }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw ReleaseError.failed }
        if let token, let input {
            defer { try? input.fileHandleForWriting.close() }
            do {
                try input.fileHandleForWriting.write(contentsOf: Data("Authorization: Bearer \(token)\n".utf8))
            } catch {
                if process.isRunning { process.terminate() }
                process.waitUntilExit()
                throw ReleaseError.failed
            }
        }
        let status = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if status == "404" {
            try? FileManager.default.removeItem(at: file)
            return false
        }
        guard process.terminationStatus == 0, status == "200" else {
            try? FileManager.default.removeItem(at: file)
            throw ReleaseError.failed
        }
        return true
    }

    private func run(_ executable: String, _ arguments: [String], in directory: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ["PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw ReleaseError.failed }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw ReleaseError.invalidAsset(asset) }
    }
}
