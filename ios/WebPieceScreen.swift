import AVFoundation
import CryptoKit
import PeacePieceCore
import SwiftUI
import WebKit

/// Web pieces the board has opened and not closed. Leaving a piece keeps its web view, so the
/// piece resumes where it was when it is opened again. Closing, turning off, updating or
/// removing the piece, or quitting the app ends the session.
@MainActor
final class WebPieceSessions {
    private struct Session {
        let folder: URL
        let version: PieceVersion
        let controller: PieceWebController
    }

    private var sessions: [String: Session] = [:]

    fileprivate func controller(for piece: WebPiece) -> PieceWebController? {
        guard let session = sessions[piece.id] else { return nil }
        guard session.folder == piece.folder, session.version == piece.version else {
            close(piece.id)
            return nil
        }
        return session.controller
    }

    fileprivate func open(_ piece: WebPiece, rules: WKContentRuleList, settings: [String: Bool]) -> PieceWebController {
        if let controller = controller(for: piece) { return controller }
        let controller = PieceWebController(piece: piece, rules: rules, settings: settings)
        sessions[piece.id] = Session(folder: piece.folder, version: piece.version, controller: controller)
        return controller
    }

    func close(_ id: String) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        session.controller.stop()
    }

    /// Ends sessions of pieces that were removed, turned off or replaced by another version.
    func retain(_ pieces: [WebPiece]) {
        for id in Array(sessions.keys) {
            guard let piece = pieces.first(where: { $0.id == id }) else { close(id); continue }
            _ = controller(for: piece)
        }
    }
}

struct WebPieceScreen: View {
    let piece: WebPiece
    let settings: [String: Bool]
    let sessions: WebPieceSessions
    @State private var controller: PieceWebController?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let controller {
                PieceWebView(controller: controller, settings: settings)
                    .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
            } else if let errorMessage {
                ContentUnavailableView("피스를 열 수 없습니다", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
            } else {
                ProgressView("피스 여는 중")
            }
        }
        .task {
            if let existing = sessions.controller(for: piece) {
                controller = existing
                return
            }
            do {
                let rules = WebPieceContentRules(piece: piece)
                let compiled = try await WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: rules.identifier,
                    encodedContentRuleList: rules.json
                )
                guard let compiled else { throw CancellationError() }
                Self.activatePlaybackAudioSession()
                controller = sessions.open(piece, rules: compiled, settings: settings)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Lets web pieces keep sound while muted and continue in Picture in Picture after leaving the app.
    private static func activatePlaybackAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }
}

/// Per-piece content rules: block every remote request, then re-allow only the
/// `https` origins the piece declared in `ios.web.network`.
struct WebPieceContentRules {
    let identifier: String
    let json: String

    init(piece: WebPiece) {
        self.init(pieceID: piece.id, origins: piece.manifest.webNetworkOrigins)
    }

    init(pieceID: String, origins: [WebPieceNetworkOrigin]) {
        var rules: [[String: Any]] = [
            ["trigger": ["url-filter": "^https?://"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^wss?://"], "action": ["type": "block"]],
        ]
        rules += origins.map {
            ["trigger": ["url-filter": $0.urlFilter], "action": ["type": "ignore-previous-rules"]]
        }
        let data = (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("[]".utf8)
        json = String(decoding: data, as: UTF8.self)
        if origins.isEmpty {
            identifier = "peace-piece-local-resources"
        } else {
            let digest = SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
            identifier = "peace-piece-web-\(pieceID)-\(digest)"
        }
    }
}

private struct PieceWebView: UIViewControllerRepresentable {
    let controller: PieceWebController
    let settings: [String: Bool]

    func makeUIViewController(context: Context) -> PieceWebController {
        controller.updateSettings(settings)
        return controller
    }

    func updateUIViewController(_ controller: PieceWebController, context: Context) {
        controller.updateSettings(settings)
    }
}

fileprivate final class PieceWebController: UIViewController, WKNavigationDelegate {
    private let piece: WebPiece
    private let webView: WKWebView
    private var settings: [String: Bool]
    private var halfFolded = false {
        didSet {
            if halfFolded != oldValue { sendPosture() }
        }
    }

    init(piece: WebPiece, rules: WKContentRuleList, settings: [String: Bool]) {
        self.piece = piece
        self.settings = settings
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        let digest = Array(SHA256.hash(data: Data(piece.id.utf8)))
        let identifier = UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]
        ))
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: identifier)
        configuration.userContentController.add(rules)
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.initialSettingsScript(settings),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(piece:rules:)") }

    override func loadView() { view = webView }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 27.1, *) {
            webView.addInteraction(UIHingeInteraction { [weak self] _, update in
                self?.halfFolded = update.hinge?.status == .partiallyOpen
            })
        }
        webView.navigationDelegate = self
        webView.loadFileURL(piece.entryPoint, allowingReadAccessTo: piece.webRoot)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, let frame = action.targetFrame else { return .cancel }
        if !frame.isMainFrame, url.absoluteString == "about:srcdoc" || url.absoluteString == "about:blank" {
            return .allow
        }
        guard url.isFileURL else { return .cancel }
        let root = piece.webRoot.resolvingSymlinksInPath().pathComponents
        let location = url.resolvingSymlinksInPath().pathComponents
        return location.count > root.count && location.starts(with: root) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        sendPosture()
        publishSettings()
    }

    /// Ends the piece's page, stopping its media and scripts, when the session closes.
    func stop() {
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.loadHTMLString("", baseURL: nil)
    }

    func updateSettings(_ settings: [String: Bool]) {
        guard self.settings != settings else { return }
        self.settings = settings
        publishSettings()
    }

    private func publishSettings() {
        webView.callAsyncJavaScript(
            """
            window.pieceSettings = Object.freeze(values);
            window.dispatchEvent(new Event('piece-settings-change'));
            """,
            arguments: ["values": settings],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    private static func initialSettingsScript(_ settings: [String: Bool]) -> String {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(settings),
              let literal = try? encoder.encode(String(decoding: data, as: UTF8.self))
        else { return "window.pieceSettings = Object.freeze({});" }
        return "window.pieceSettings = Object.freeze(JSON.parse(\(String(decoding: literal, as: UTF8.self))));"
    }

    private func sendPosture() {
        webView.evaluateJavaScript(
            "window.pieceHalfFolded = \(halfFolded); window.dispatchEvent(new Event('piece-posture-change'));",
            completionHandler: nil
        )
    }
}
