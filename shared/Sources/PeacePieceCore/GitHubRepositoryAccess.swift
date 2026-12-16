import Foundation
import Security
import SwiftUI

private typealias LocalState<Value> = SwiftUI.State<Value>

public struct GitHubRepositoryCredentials: Sendable {
    private static let service = "io.github.s12171934.peace-piece.github-token"

    public init() {}

    public func token(for repository: GitHubPieceRepository) throws -> String? {
        var query = item(for: repository)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data, let token = String(data: data, encoding: .utf8)
        else { throw AccessError.keychain }
        return token
    }

    public func save(_ input: String, for repository: GitHubPieceRepository) throws {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.range(of: #"\A[A-Za-z0-9_]+\z"#, options: .regularExpression) != nil else {
            throw AccessError.invalidToken
        }
        let query = item(for: repository)
        let data = Data(token.utf8)
        let updates = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw AccessError.keychain }

        var newItem = query
        newItem[kSecValueData as String] = data
        #if os(iOS)
        newItem[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        let added = SecItemAdd(newItem as CFDictionary, nil)
        if added == errSecDuplicateItem {
            guard SecItemUpdate(query as CFDictionary, updates as CFDictionary) == errSecSuccess else {
                throw AccessError.keychain
            }
        } else if added != errSecSuccess {
            throw AccessError.keychain
        }
    }

    public func remove(for repository: GitHubPieceRepository) throws {
        let status = SecItemDelete(item(for: repository) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw AccessError.keychain }
    }

    private func item(for repository: GitHubPieceRepository) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: repository.id
        ]
    }

    private enum AccessError: LocalizedError {
        case keychain, invalidToken

        var errorDescription: String? {
            switch self {
            case .keychain: "키체인의 저장소 토큰을 사용할 수 없습니다. 기기의 잠금 상태를 확인해 주세요."
            case .invalidToken: "GitHub에서 발급한 접근 토큰을 입력하세요."
            }
        }
    }
}

public struct GitHubRepositoryAccess: View {
    @Environment(\.dismiss) private var dismiss
    @LocalState private var input = ""
    @LocalState private var hasToken = false
    @LocalState private var errorMessage: String?

    let repository: GitHubPieceRepository
    let onChange: () -> Void
    private let credentials = GitHubRepositoryCredentials()

    public init(repository: GitHubPieceRepository, onChange: @escaping () -> Void) {
        self.repository = repository
        self.onChange = onChange
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("저장소", value: repository.id)
                    LabeledContent("토큰", value: hasToken ? "저장됨" : "없음")
                    SecureField(hasToken ? "새 접근 토큰" : "접근 토큰", text: $input)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                        .privacySensitive()
                    Button("토큰 저장", action: save)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if hasToken {
                        Button("저장된 토큰 삭제", role: .destructive, action: remove)
                    }
                } footer: {
                    Text("GitHub에서 이 저장소를 선택하고 Contents 읽기 권한을 부여한 토큰을 사용하세요.")
                }
            }
            .navigationTitle("저장소 접근")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                }
            }
            .task {
                do { hasToken = try credentials.token(for: repository) != nil }
                catch { errorMessage = error.localizedDescription }
            }
            .alert("저장소 접근", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("확인", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 350)
        #endif
    }

    private func save() {
        do {
            try credentials.save(input, for: repository)
            input = ""
            hasToken = true
            onChange()
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func remove() {
        do {
            try credentials.remove(for: repository)
            hasToken = false
            input = ""
            onChange()
        } catch { errorMessage = error.localizedDescription }
    }
}
