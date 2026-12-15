import AppKit
import Darwin
import SwiftUI

enum PieceRuntimeError: LocalizedError {
    case missingLibrary, incompatibleLibrary, unavailableDataDirectory, startupFailed, installationInProgress, disabled

    var errorDescription: String? {
        switch self {
        case .missingLibrary: "이 피스의 실행 파일을 준비한 뒤 다시 열어 주세요."
        case .incompatibleLibrary: "이 피스의 실행 파일이 보드의 실행 인터페이스와 호환되지 않습니다."
        case .unavailableDataDirectory: "피스의 데이터 폴더를 준비할 수 없습니다."
        case .startupFailed: "피스가 화면을 열지 못했습니다."
        case .installationInProgress: "피스의 설치 상태를 변경하는 중입니다. 완료한 뒤 다시 열어 주세요."
        case .disabled: "먼저 피스를 켜 주세요."
        }
    }
}

struct PieceTheme: Encodable, Equatable {
    enum Appearance: String, Encodable { case light, dark }

    let appearance: Appearance
    let background: String
    let secondary: String
    let accent: String
}

@MainActor
final class PieceRuntime {
    private typealias Version = @convention(c) () -> UInt32
    private typealias Identifier = @convention(c) () -> UnsafePointer<CChar>?
    private typealias Start = @convention(c) (UnsafePointer<CChar>) -> UInt64
    private typealias GetView = @convention(c) (UInt64) -> UnsafeMutableRawPointer?
    private typealias Stop = @convention(c) (UInt64) -> Void
    private typealias UpdateTheme = @convention(c) (UInt64, UnsafePointer<CChar>) -> Void

    let pieceID: String
    let title: String
    let surface: NSView
    private let library: UnsafeMutableRawPointer
    private let stop: Stop
    private let updateTheme: UpdateTheme?
    private var session: UInt64
    private var lastTheme: PieceTheme?

    init(piece: InstalledPiece, libraryURL: URL, dataDirectory: URL) throws {
        // Objective-C classes and pending module callbacks can outlive the mounted view.
        guard let library = dlopen(libraryURL.path, RTLD_NOW | RTLD_LOCAL | RTLD_NODELETE) else {
            throw PieceRuntimeError.incompatibleLibrary
        }
        var started = false
        defer { if !started { dlclose(library) } }

        guard let versionSymbol = dlsym(library, "peace_piece_runtime_version"),
              unsafeBitCast(versionSymbol, to: Version.self)() == 1,
              let idSymbol = dlsym(library, "peace_piece_runtime_id"),
              let id = unsafeBitCast(idSymbol, to: Identifier.self)(),
              String(validatingCString: id) == piece.id,
              let startSymbol = dlsym(library, "peace_piece_runtime_start"),
              let viewSymbol = dlsym(library, "peace_piece_runtime_view"),
              let stopSymbol = dlsym(library, "peace_piece_runtime_stop")
        else { throw PieceRuntimeError.incompatibleLibrary }

        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        } catch {
            throw PieceRuntimeError.unavailableDataDirectory
        }
        let start = unsafeBitCast(startSymbol, to: Start.self)
        let stop = unsafeBitCast(stopSymbol, to: Stop.self)
        let session = dataDirectory.path.withCString(start)
        guard session != 0 else { throw PieceRuntimeError.startupFailed }
        guard let pointer = unsafeBitCast(viewSymbol, to: GetView.self)(session),
              let view = Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue() as? NSView else {
            stop(session)
            throw PieceRuntimeError.startupFailed
        }

        pieceID = piece.id
        title = piece.revision.manifest.title
        surface = view
        self.library = library
        self.stop = stop
        updateTheme = dlsym(library, "peace_piece_runtime_update_theme").map { unsafeBitCast($0, to: UpdateTheme.self) }
        self.session = session
        started = true
    }

    func applyTheme(_ theme: PieceTheme) {
        guard session != 0, let updateTheme, lastTheme != theme,
              let data = try? JSONEncoder().encode(theme),
              let payload = String(data: data, encoding: .utf8) else { return }
        payload.withCString { updateTheme(session, $0) }
        lastTheme = theme
    }

    func close() {
        guard session != 0 else { return }
        let activeSession = session
        session = 0
        stop(activeSession)
        dlclose(library)
    }
}

struct PieceRuntimeSurface: NSViewRepresentable {
    let runtime: PieceRuntime
    let theme: PieceTheme

    func makeNSView(context: Context) -> NSView { runtime.surface }
    func updateNSView(_ nsView: NSView, context: Context) { runtime.applyTheme(theme) }
}
