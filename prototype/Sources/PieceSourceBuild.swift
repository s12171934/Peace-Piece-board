import Foundation

struct PieceSourceBuild: Codable, Equatable, Sendable {
    let manifestPath: String

    func build(from archive: URL, in staging: URL, to runtime: URL) throws {
        let inherited = ProcessInfo.processInfo.environment
        let cargo = try cargoExecutable(in: inherited)
        let source = staging.appending(path: "source", directoryHint: .isDirectory)
        let target = staging.appending(path: "build", directoryHint: .isDirectory)
        let files = FileManager.default
        try files.createDirectory(at: source, withIntermediateDirectories: false)
        defer {
            try? files.removeItem(at: source)
            try? files.removeItem(at: target)
        }
        _ = try run(URL(fileURLWithPath: "/usr/bin/tar"), ["-xf", archive.path, "-C", source.path],
                    in: staging, phase: "소스 풀기")

        let manifest = source.appending(path: manifestPath).resolvingSymlinksInPath()
        guard Self.isInside(manifest, directory: source),
              (try? manifest.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw BuildError.invalidManifest
        }

        var environment = inherited.filter { key, _ in
            ["HOME", "USER", "TMPDIR", "LANG", "CARGO_HOME", "RUSTUP_HOME", "RUSTUP_TOOLCHAIN",
             "http_proxy", "https_proxy", "no_proxy", "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY"].contains(key)
        }
        environment["PATH"] = cargo.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["MACOSX_DEPLOYMENT_TARGET"] = "14.0"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        let manifestOptions = ["--locked", "--manifest-path", manifest.path]
        let metadata = try run(cargo, ["metadata", "--no-deps", "--format-version", "1"] + manifestOptions,
                               in: staging, environment: environment, phase: "빌드 선언 검증")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let info = try? decoder.decode(CargoMetadata.self, from: metadata),
              Self.isInside(URL(fileURLWithPath: info.workspaceRoot), directory: source),
              info.packages.contains(where: { package in
                  Self.matches(manifest, path: package.manifestPath) && package.targets.contains(where: \.isDynamicLibrary)
              }) else { throw BuildError.invalidManifest }

        let buildOptions = manifestOptions + ["--lib", "--release", "--target", "aarch64-apple-darwin", "--target-dir", target.path]
        _ = try run(cargo, ["check"] + buildOptions, in: staging, environment: environment, phase: "코드 검증")
        let build = try run(cargo, ["build", "--message-format=json-render-diagnostics"] + buildOptions,
                            in: staging, environment: environment, phase: "런타임 빌드")
        let lines: [Substring] = String(decoding: build, as: UTF8.self).split(whereSeparator: \.isNewline)
        var libraries = Set<URL>()
        for line in lines {
            guard let artifact = try? decoder.decode(CargoArtifact.self, from: Data(line.utf8)),
                  artifact.reason == "compiler-artifact", artifact.target.isDynamicLibrary,
                  Self.matches(manifest, path: artifact.manifestPath) else { continue }
            for filename in artifact.filenames {
                let file = URL(fileURLWithPath: filename).resolvingSymlinksInPath()
                if file.pathExtension == "dylib" && Self.isInside(file, directory: target) { libraries.insert(file) }
            }
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        guard libraries.count == 1, let library = libraries.first,
              (try? library.resourceValues(forKeys: keys).isRegularFile) == true else { throw BuildError.missingLibrary }

        try files.createDirectory(at: runtime.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.copyItem(at: library, to: runtime)
        _ = try run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--force", "--sign", "-", "--timestamp=none", runtime.path],
                    in: staging, phase: "런타임 서명")
    }

    private struct CargoMetadata: Decodable {
        let workspaceRoot: String
        let packages: [CargoPackage]
    }

    private struct CargoPackage: Decodable {
        let manifestPath: String
        let targets: [CargoTarget]
    }

    private struct CargoTarget: Decodable {
        let crateTypes: [String]
        var isDynamicLibrary: Bool { crateTypes.contains("cdylib") }
    }

    private struct CargoArtifact: Decodable {
        let reason: String
        let manifestPath: String
        let filenames: [String]
        let target: CargoTarget
    }

    private enum BuildError: LocalizedError {
        case cargoUnavailable, invalidManifest, missingLibrary, failed(phase: String, detail: String)

        var errorDescription: String? {
            switch self {
            case .cargoUnavailable: "피스를 빌드하려면 이 Mac에 Rust와 Cargo가 필요합니다."
            case .invalidManifest: "소스 패키지에 런타임용 Cargo cdylib 선언이 필요합니다."
            case .missingLibrary: "빌드에서 피스 런타임 파일을 찾을 수 없습니다."
            case let .failed(phase, detail): detail.isEmpty ? "\(phase)에 실패했습니다." : "\(phase)에 실패했습니다. \(detail)"
            }
        }
    }

    private func cargoExecutable(in environment: [String: String]) throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let cargoHome = environment["CARGO_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: ".cargo")
        let directories = [cargoHome.appending(path: "bin")] + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        guard let executable = directories.map({ $0.appending(path: "cargo") })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { throw BuildError.cargoUnavailable }
        return executable
    }

    private static func matches(_ manifest: URL, path: String) -> Bool {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path == manifest.path
    }

    private static func isInside(_ file: URL, directory: URL) -> Bool {
        let root = directory.resolvingSymlinksInPath().pathComponents
        return file.resolvingSymlinksInPath().pathComponents.starts(with: root)
    }

    private func run(
        _ executable: URL, _ arguments: [String], in directory: URL,
        environment: [String: String] = ["PATH": "/usr/bin:/bin"], phase: String
    ) throws -> Data {
        let log = directory.appending(path: "build.log")
        try Data().write(to: log)
        defer { try? FileManager.default.removeItem(at: log) }
        let stderr = try FileHandle(forWritingTo: log)
        defer { try? stderr.close() }

        let process = Process()
        let stdout = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout
        process.standardError = stderr
        do { try process.run() } catch { throw BuildError.failed(phase: phase, detail: error.localizedDescription) }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let handle = try FileHandle(forReadingFrom: log)
            defer { try? handle.close() }
            let length = try handle.seekToEnd()
            try handle.seek(toOffset: length > 4096 ? length - 4096 : 0)
            let lines = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self).split(whereSeparator: \.isNewline)
            let detail = lines.first(where: { $0.hasPrefix("error") && !$0.hasPrefix("error: could not compile") }) ?? lines.last
            throw BuildError.failed(phase: phase, detail: detail.map(String.init) ?? "")
        }
        return output
    }
}
