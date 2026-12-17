import Darwin
import Foundation

struct PieceBackgroundServices {
    static let executableName = "piece-background"

    private enum ServiceError: LocalizedError {
        case start, stop

        var errorDescription: String? {
            switch self {
            case .start: "피스의 백그라운드 작업을 시작할 수 없습니다."
            case .stop: "피스의 백그라운드 작업을 종료할 수 없습니다."
            }
        }
    }

    let directory: URL
    var bundledExecutable = Bundle.main.bundleURL.appending(path: "Contents/Helpers/\(Self.executableName)")

    private let domain = "gui/\(getuid())"
    // launchctl returns this status when the service label is absent from the domain.
    private static let serviceMissing: Int32 = 113
    private static let exitTimeout = 10

    func start(_ id: String, library: URL, data: URL) throws {
        let label = label(for: id)
        let target = "\(domain)/\(label)"
        let status = try launchctl(["print", target])
        // A board restart must leave a registered job and its process alone.
        guard status != 0 else { return }
        guard status == Self.serviceMissing else { throw ServiceError.start }

        let files = FileManager.default
        let folder = directory.appending(path: id, directoryHint: .isDirectory)
        let staged = folder.appending(path: UUID().uuidString)
        let executable = folder.appending(path: Self.executableName)
        let plist = folder.appending(path: "agent.plist")
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.createDirectory(at: data, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: staged) }
        try files.copyItem(at: bundledExecutable, to: staged)
        guard rename(staged.path, executable.path) == 0 else { throw ServiceError.start }

        let configuration: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable.path, id, library.path, data.path],
            "KeepAlive": true,
            "ExitTimeOut": Self.exitTimeout,
            "ProcessType": "Background"
        ]
        try PropertyListSerialization.data(fromPropertyList: configuration, format: .xml, options: 0)
            .write(to: plist, options: .atomic)
        let bootstrap = try launchctl(["bootstrap", domain, plist.path])
        if bootstrap != 0, try launchctl(["print", target]) != 0 { throw ServiceError.start }
    }

    func stop(_ id: String) async throws {
        let target = "\(domain)/\(label(for: id))"
        let status = try launchctl(["print", target])
        guard status != Self.serviceMissing else { return }
        guard status == 0 else { throw ServiceError.stop }
        let result = try launchctl(["bootout", target])
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(Self.exitTimeout + 2)
        // bootout initiates termination. Keep the installed files available through background_stop.
        while try launchctl(["print", target]) != Self.serviceMissing {
            guard result == 0, clock.now < deadline else { throw ServiceError.stop }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    func discardFiles(for id: String) {
        try? FileManager.default.removeItem(at: directory.appending(path: id, directoryHint: .isDirectory))
    }

    private func label(for id: String) -> String { "\(ShellUpdatePackage.identifier).background.\(id)" }

    private func launchctl(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
