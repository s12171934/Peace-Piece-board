import AppKit
import Combine
import Foundation
import PeacePieceCore
import SwiftUI

@MainActor
final class ShellUpdater: ObservableObject {
    private let defaults: UserDefaults
    private let installed = Bundle.main.bundleURL
    private var handingOff = false
    private var automaticTask: Task<Void, Never>?
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "미지정"

    var versionLabel: String {
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return version }
        return "\(version) (\(build))"
    }

    @Published var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "shell.automaticUpdates")
            scheduleAutomaticUpdates()
        }
    }
    @Published private(set) var status: String?
    @Published private(set) var busy = false
    @Published private(set) var available: ShellRelease?
    @Published private(set) var prepared: ShellUpdatePackage?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        automatic = defaults.bool(forKey: "shell.automaticUpdates")
    }

    func check(download: Bool = false) async {
        guard !busy, !handingOff, let current = PieceVersion(version) else { return }
        busy = true
        status = "보드 업데이트 확인 중"
        defer { busy = false }
        do {
            let release = try await ShellRelease.newer(than: current)
            try Task.checkCancellation()
            available = release
            if let release {
                if download {
                    try await prepare(release)
                } else {
                    status = nil
                }
            } else {
                status = "설치할 새 보드 버전이 없습니다."
            }
        } catch is CancellationError {
            status = nil
        } catch {
            status = error.localizedDescription
        }
    }

    func downloadAvailableRelease() async {
        guard let available, !busy, !handingOff else { return }
        busy = true
        defer { busy = false }
        do { try await prepare(available) }
        catch is CancellationError { status = nil }
        catch { status = error.localizedDescription }
    }

    func scheduleAutomaticUpdates() {
        automaticTask?.cancel()
        automaticTask = nil
        guard automatic else { return }
        automaticTask = Task { [weak self] in
            while !Task.isCancelled {
                if self?.busy == true {
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                guard let self else { return }
                await self.check(download: true)
                do { try await Task.sleep(for: .seconds(3600)) }
                catch { return }
            }
        }
    }

    func installAndRestart() {
        guard let prepared, !busy, !handingOff else { return }
        do {
            try prepared.launchHelper(restart: true)
            handingOff = true
            NSApp.terminate(nil)
        } catch {
            status = error.localizedDescription
        }
    }

    func applicationWillTerminate() {
        guard let prepared, !handingOff else { return }
        if automatic {
            do {
                try prepared.launchHelper(restart: false)
                handingOff = true
            } catch {
                prepared.discard()
            }
        } else {
            prepared.discard()
        }
    }

    private func prepare(_ release: ShellRelease) async throws {
        if let prepared, prepared.version >= release.version {
            status = nil
            return
        }
        status = "보드 \(release.version) 다운로드 및 검증 중"
        let target = installed
        let task = Task.detached(priority: .utility) {
            try await ShellUpdatePackage.stage(release, for: target)
        }
        let update = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else {
            update.discard()
            throw CancellationError()
        }
        prepared?.discard()
        prepared = update
        status = nil
    }
}

struct ShellUpdateControls: View {
    @EnvironmentObject private var updater: ShellUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("보드 버전", value: updater.versionLabel)
            Toggle("보드 자동 업데이트", isOn: $updater.automatic).toggleStyle(.switch)
            if updater.automatic {
                Text("앱을 열 때와 실행 중 1시간마다 확인하고, 준비된 업데이트는 보드를 종료할 때 설치합니다.")
                    .font(.callout)
            }
            if let prepared = updater.prepared {
                Text("보드 \(prepared.version.description) 설치 준비 완료").font(.callout)
            }
            if let status = updater.status {
                Text(status).font(.callout)
            }
            HStack {
                Button("보드 업데이트 확인") { Task { await updater.check() } }
                if let release = updater.available,
                   updater.prepared.map({ $0.version < release.version }) ?? true {
                    Button("보드 \(release.version.description) 받기") {
                        Task { await updater.downloadAvailableRelease() }
                    }
                }
                if updater.prepared != nil {
                    Button("설치 및 재실행") { updater.installAndRestart() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .disabled(updater.busy)
        }
    }
}
