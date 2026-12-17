import AppKit
import SwiftUI

enum PieceRuntimeError: LocalizedError {
    case missingLibrary, incompatibleLibrary, unavailableDataDirectory, startupFailed, installationInProgress, disabled
    case unavailableSettings

    var errorDescription: String? {
        switch self {
        case .missingLibrary: "이 피스의 실행 파일을 준비한 뒤 다시 열어 주세요."
        case .incompatibleLibrary: "이 피스의 실행 파일이 보드의 실행 인터페이스와 호환되지 않습니다."
        case .unavailableDataDirectory: "피스의 데이터 폴더를 준비할 수 없습니다."
        case .startupFailed: "피스가 화면을 열지 못했습니다."
        case .installationInProgress: "피스의 설치 상태를 변경하는 중입니다. 완료한 뒤 다시 열어 주세요."
        case .disabled: "먼저 피스를 켜 주세요."
        case .unavailableSettings: "이 피스의 모듈 설정 화면을 열 수 없습니다."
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
    private typealias GetView = @convention(c) (UInt64) -> UnsafeMutableRawPointer?
    private typealias UpdateTheme = @convention(c) (UInt64, UnsafePointer<CChar>) -> Void

    let pieceID: String
    let title: String
    let surface: NSView
    private var library: PieceRuntimeLibrary?
    private let stop: PieceRuntimeLibrary.Stop
    private let getSettingsView: GetView?
    private let updateTheme: UpdateTheme?
    private var session: UInt64
    private var lastTheme: PieceTheme?

    init(piece: InstalledPiece, libraryURL: URL, dataDirectory: URL) throws {
        guard let library = PieceRuntimeLibrary(path: libraryURL.path, pieceID: piece.id),
              let legacyStart = library.symbol("start"),
              let viewSymbol = library.symbol("view"),
              let stopSymbol = library.symbol("stop")
        else { throw PieceRuntimeError.incompatibleLibrary }

        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        } catch {
            throw PieceRuntimeError.unavailableDataDirectory
        }
        let clientStart = piece.revision.manifest.runtimeBackground == true ? library.symbol("client_start") : nil
        let start = unsafeBitCast(clientStart ?? legacyStart, to: PieceRuntimeLibrary.Start.self)
        let stop = unsafeBitCast(stopSymbol, to: PieceRuntimeLibrary.Stop.self)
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
        getSettingsView = library.symbol("settings_view").map { unsafeBitCast($0, to: GetView.self) }
        updateTheme = library.symbol("update_theme").map { unsafeBitCast($0, to: UpdateTheme.self) }
        self.session = session
    }

    func applyTheme(_ theme: PieceTheme) {
        guard session != 0, let updateTheme, lastTheme != theme,
              let data = try? JSONEncoder().encode(theme),
              let payload = String(data: data, encoding: .utf8) else { return }
        payload.withCString { updateTheme(session, $0) }
        lastTheme = theme
    }

    func settingsView() throws -> NSView {
        guard session != 0,
              let pointer = getSettingsView?(session),
              let view = Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue() as? NSView
        else { throw PieceRuntimeError.unavailableSettings }
        return view
    }

    func close() {
        guard session != 0 else { return }
        let activeSession = session
        session = 0
        stop(activeSession)
        library = nil
    }
}

/// Hosts a piece view and reports the minimum size its Auto Layout constraints require,
/// so SwiftUI carries it up to the window's content minimum (and grows the window) instead of squeezing the piece.
final class PieceSurfaceContainer: NSView {
    let surface: NSView
    private(set) var minimumSize: CGSize = .zero

    init(surface: NSView) {
        self.surface = surface
        super.init(frame: .zero)
        surface.translatesAutoresizingMaskIntoConstraints = false
        addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        minimumSize = Self.measure(surface)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private static func measure(_ view: NSView) -> CGSize {
        let size = view.fittingSize
        return CGSize(width: size.width.isFinite ? ceil(max(0, size.width)) : 0,
                      height: size.height.isFinite ? ceil(max(0, size.height)) : 0)
    }

    // A piece may change its minimum (for example by collapsing a panel); re-report it to SwiftUI.
    override func layout() {
        super.layout()
        let measured = Self.measure(surface)
        if measured != minimumSize {
            minimumSize = measured
            invalidateIntrinsicContentSize()
        }
    }
}

struct PieceRuntimeSurface: NSViewRepresentable {
    let runtime: PieceRuntime
    let theme: PieceTheme
    let surface: NSView

    init(runtime: PieceRuntime, theme: PieceTheme, surface: NSView? = nil) {
        self.runtime = runtime
        self.theme = theme
        self.surface = surface ?? runtime.surface
    }

    func makeNSView(context: Context) -> PieceSurfaceContainer { PieceSurfaceContainer(surface: surface) }
    func updateNSView(_ nsView: PieceSurfaceContainer, context: Context) { runtime.applyTheme(theme) }

    static func dismantleNSView(_ nsView: PieceSurfaceContainer, coordinator: ()) {
        if nsView.surface.superview === nsView { nsView.surface.removeFromSuperview() }
    }

    /// Never propose less than the piece's Auto Layout minimum; take all extra space otherwise.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PieceSurfaceContainer, context: Context) -> CGSize? {
        let minimum = nsView.minimumSize
        return CGSize(width: max(minimum.width, proposal.width.map { $0.isFinite ? $0 : minimum.width } ?? minimum.width),
                      height: max(minimum.height, proposal.height.map { $0.isFinite ? $0 : minimum.height } ?? minimum.height))
    }
}
