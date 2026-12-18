import SwiftUI

struct PieceSettingsSection: View {
    let piece: WebPiece
    let preferences: PiecePreferences

    var body: some View {
        Section {
            Toggle("피스 켜기", isOn: Binding(
                get: { preferences.isEnabled(piece) },
                set: { preferences.setEnabled($0, for: piece) }
            ))
            if piece.manifest.presentation?.sidebar != nil {
                Toggle("빠른 열기에 표시", isOn: Binding(
                    get: { preferences.showsInQuickOpen(piece) },
                    set: { preferences.setQuickOpen($0, for: piece) }
                ))
            }

            ForEach(piece.manifest.webSettings) { toggle in
                Toggle(isOn: Binding(
                    get: { preferences.value(for: toggle, in: piece) },
                    set: { preferences.set($0, for: toggle, in: piece) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(toggle.title)
                        if let detail = toggle.detail, !detail.isEmpty {
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if preferences.hasCustomWebSettings(for: piece) {
                Button("피스 동작 기본값 복원") { preferences.resetWebSettings(for: piece) }
            }

            LabeledContent("버전", value: piece.version.description)
            LabeledContent("실행 방식", value: "웹 피스")
            if let source = piece.repository, let url = URL(string: source.address) {
                Link(destination: url) {
                    Label("GitHub 저장소", systemImage: "arrow.up.right.square")
                }
            }
        } header: {
            Label(piece.title, systemImage: piece.icon)
        }
    }
}

struct OpenedWebPiece: View {
    @Environment(\.dismiss) private var dismiss
    let piece: WebPiece
    let preferences: PiecePreferences
    let sessions: WebPieceSessions

    var body: some View {
        NavigationStack {
            pieceScreen
                .navigationTitle(piece.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // Going back to the board keeps the piece running; Close ends it.
                    ToolbarItem(placement: .topBarLeading) {
                        Button("보드", systemImage: "chevron.down") { dismiss() }
                            .accessibilityHint("피스를 열어 둔 채 보드로 돌아갑니다.")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("닫기") {
                            dismiss()
                            sessions.close(piece.id)
                        }
                        .accessibilityHint("피스를 종료합니다. 작업 상태가 사라집니다.")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            Form { PieceSettingsSection(piece: piece, preferences: preferences) }
                                .navigationTitle("피스 설정")
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            Label("피스 설정", systemImage: "gearshape")
                        }
                    }
                }
        }
        .onChange(of: preferences.isEnabled(piece)) {
            if !preferences.isEnabled(piece) { dismiss() }
        }
    }

    @ViewBuilder private var pieceScreen: some View {
        let screen = WebPieceScreen(piece: piece, settings: preferences.webSettings(for: piece), sessions: sessions)
        if #available(iOS 27.1, *) {
            // Keep the board controls above the piece so the side bar cannot narrow its viewport.
            screen.toolbarVerticalBehavior(.disabled)
        } else {
            screen
        }
    }
}
