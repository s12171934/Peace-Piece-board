import Foundation

public struct GitHubPieceRepository: Codable, Hashable, Identifiable, Sendable {
    public let id: String

    public init?(_ address: String) {
        guard let url = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil
        else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count == 2 else { return nil }
        let owner = parts[0]
        let name = parts[1].lowercased().hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        guard owner.range(of: #"\A[A-Za-z0-9][A-Za-z0-9-]{0,38}\z"#, options: .regularExpression) != nil,
              name != ".", name != "..",
              name.range(of: #"\A[A-Za-z0-9._-]{1,100}\z"#, options: .regularExpression) != nil
        else { return nil }
        id = "\(owner)/\(name)".lowercased()
    }

    public var address: String { "https://github.com/\(id)" }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let repository = Self(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a GitHub repository URL")
        }
        self = repository
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(address)
    }
}
