import CryptoKit
import Foundation
import PeacePieceCore

struct GitHubPieceRevision: Sendable {
    let repository: GitHubPieceRepository
    let commit: String
    let manifest: WebPieceManifest
    fileprivate let declaration: Data
    fileprivate let files: [GitTree.Entry]
}

private struct GitCommit: Decodable {
    struct Commit: Decodable {
        struct Tree: Decodable { let sha: String }
        let tree: Tree
    }
    let sha: String
    let commit: Commit
}

private struct GitTree: Decodable {
    struct Entry: Decodable, Sendable {
        let path: String
        let mode: String
        let type: String
        let sha: String
        let size: Int?

        var isRegularFile: Bool { type == "blob" && (mode == "100644" || mode == "100755") }
        var isDirectory: Bool { type == "tree" && mode == "040000" }
    }
    let tree: [Entry]
    let truncated: Bool
}

enum GitHubPieceError: LocalizedError {
    case invalidAddress, unavailable, emptyRepository, authenticationFailed, rateLimited, missingWebRuntime, invalidTree, invalidDownload

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "https://github.com/소유자/저장소 형식의 주소를 입력하세요."
        case .unavailable: "GitHub 저장소를 읽을 수 없습니다. 비공개 저장소는 저장소 접근에서 토큰을 등록해 주세요."
        case .emptyRepository: "저장소 기본 브랜치에 아직 커밋이 없습니다."
        case .authenticationFailed: "토큰으로 저장소를 읽을 수 없습니다. 만료 여부와 저장소의 Contents 읽기 권한을 확인해 주세요."
        case .rateLimited: "GitHub 요청 한도에 도달했습니다. 잠시 뒤 다시 시도해 주세요."
        case .missingWebRuntime: "이 저장소의 기본 브랜치에 iPhone용 웹 런타임이 없습니다."
        case .invalidTree: "저장소의 웹 런타임 파일 목록을 검증할 수 없습니다."
        case .invalidDownload: "받은 파일 내용이 검증한 Git 커밋과 다릅니다."
        }
    }
}

struct GitHubPieceSource: Sendable {
    private static let maxPackageBytes = 64 * 1024 * 1024
    private let session: URLSession

    init(session: URLSession? = nil) {
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: GitHubRedirectPolicy(),
            delegateQueue: nil
        )
    }

    func verify(_ repository: GitHubPieceRepository, token: String? = nil) async throws -> GitHubPieceRevision {
        let api = apiURL(repository)
        let head = try await decode(GitCommit.self, from: api.appending(path: "commits/HEAD"), token: token)
        guard Self.isSHA(head.sha), Self.isSHA(head.commit.tree.sha) else { throw GitHubPieceError.invalidTree }
        let trees = api.appending(path: "git/trees")
        let root = try await decode(GitTree.self, from: trees.appending(path: head.commit.tree.sha), token: token)
        guard !root.truncated,
              let declaration = root.tree.first(where: { $0.path == "piece.json" && $0.isRegularFile }),
              Self.isSHA(declaration.sha),
              let size = declaration.size, (1...65_536).contains(size)
        else { throw WebPieceError.invalidManifest }
        let manifestData = try await readFile(declaration, repository: repository, commit: head.sha, token: token)
        guard let manifest = try? JSONDecoder().decode(WebPieceManifest.self, from: manifestData) else {
            if let dictionary = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
               (dictionary["ios"] as? [String: Any])?["web"] == nil {
                throw GitHubPieceError.missingWebRuntime
            }
            throw WebPieceError.invalidManifest
        }
        guard manifest.isValid else { throw WebPieceError.invalidManifest }
        guard let entry = manifest.webEntryComponents else { throw WebPieceError.invalidEntryPoint }
        guard let web = root.tree.first(where: { $0.path == "web" && $0.isDirectory }),
              Self.isSHA(web.sha) else { throw GitHubPieceError.invalidTree }
        let webTreeURL = trees.appending(path: web.sha).appending(queryItems: [URLQueryItem(name: "recursive", value: "1")])
        let tree = try await decode(GitTree.self, from: webTreeURL, token: token)
        guard !tree.truncated else { throw GitHubPieceError.invalidTree }
        var files: [GitTree.Entry] = []
        var total = 0
        var paths = Set<String>()
        for node in tree.tree {
            guard WebPieceManifest.relativeComponents(node.path) != nil, Self.isSHA(node.sha),
                  paths.insert(node.path.precomposedStringWithCanonicalMapping.lowercased()).inserted
            else { throw GitHubPieceError.invalidTree }
            if node.isDirectory { continue }
            guard node.isRegularFile, let bytes = node.size, bytes >= 0, bytes <= Self.maxPackageBytes - total
            else { throw GitHubPieceError.invalidTree }
            total += bytes
            files.append(node)
        }
        guard files.contains(where: { $0.path == entry.dropFirst().joined(separator: "/") }) else {
            throw WebPieceError.invalidEntryPoint
        }
        return GitHubPieceRevision(repository: repository, commit: head.sha, manifest: manifest, declaration: manifestData, files: files)
    }

    func download(_ revision: GitHubPieceRevision, to folder: URL, token: String? = nil) async throws {
        try revision.declaration.write(to: folder.appending(path: "piece.json"))
        let webTarget = folder.appending(path: "web", directoryHint: .isDirectory)
        for file in revision.files {
            try Task.checkCancellation()
            let data = try await readFile(file, repository: revision.repository, commit: revision.commit, prefix: "web/", token: token)
            let target = webTarget.appending(path: file.path, directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
    }

    private func rawURL(_ repository: GitHubPieceRepository, commit: String) -> URL {
        URL(string: "https://raw.githubusercontent.com")!.appending(path: "\(repository.id)/\(commit)", directoryHint: .isDirectory)
    }

    private func apiURL(_ repository: GitHubPieceRepository) -> URL {
        URL(string: "https://api.github.com")!.appending(path: "repos/\(repository.id)")
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL, token: String?) async throws -> T {
        try JSONDecoder().decode(type, from: await get(url, token: token))
    }

    private func readFile(
        _ entry: GitTree.Entry,
        repository: GitHubPieceRepository,
        commit: String,
        prefix: String = "",
        token: String?
    ) async throws -> Data {
        let data: Data
        if let token {
            let blob = apiURL(repository).appending(path: "git/blobs/\(entry.sha)")
            data = try await get(blob, token: token, accept: "application/vnd.github.raw+json")
        } else {
            let file = rawURL(repository, commit: commit).appending(path: prefix + entry.path, directoryHint: .notDirectory)
            data = try await get(file, token: nil)
        }
        var sha = Insecure.SHA1()
        sha.update(data: Data("blob \(data.count)\0".utf8))
        sha.update(data: data)
        let actual = sha.finalize().map { String(format: "%02x", $0) }.joined()
        guard data.count == entry.size, actual == entry.sha else { throw GitHubPieceError.invalidDownload }
        return data
    }

    private func get(_ url: URL, token: String?, accept: String = "application/vnd.github+json") async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        if url.host == "api.github.com" {
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue(accept, forHTTPHeaderField: "Accept")
            if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              http.url?.host == url.host, http.url?.scheme == "https" else { throw GitHubPieceError.unavailable }
        if http.statusCode == 429 || http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" && http.statusCode == 403 {
            throw GitHubPieceError.rateLimited
        }
        if token != nil && [401, 403, 404].contains(http.statusCode) {
            throw GitHubPieceError.authenticationFailed
        }
        if http.statusCode == 409, url.path.hasSuffix("/commits/HEAD") {
            throw GitHubPieceError.emptyRepository
        }
        guard http.statusCode == 200 else { throw GitHubPieceError.unavailable }
        return data
    }

    private static func isSHA(_ value: String) -> Bool {
        value.range(of: #"\A[0-9a-f]{40}\z"#, options: .regularExpression) != nil
    }
}

private final class GitHubRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let destination = request.url, destination.scheme == "https",
              destination.host == response.url?.host, destination.port == nil,
              destination.user == nil, destination.password == nil
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
