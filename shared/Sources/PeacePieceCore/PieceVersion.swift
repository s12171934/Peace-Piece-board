import Foundation

public struct PieceVersion: Codable, Comparable, CustomStringConvertible, Sendable {
    public static let zero = PieceVersion(components: ["0", "0", "0"])

    private let components: [String]

    private init(components: [String]) {
        self.components = components
    }

    public init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ part in
            !part.isEmpty && (part.count == 1 || part.first != "0")
                && part.utf8.allSatisfy { (48...57).contains($0) }
        }) else { return nil }
        self.init(components: parts.map(String.init))
    }

    public var description: String { components.joined(separator: ".") }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        guard let version = PieceVersion(value) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a version such as 1.2.3")
        }
        self = version
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    public static func < (lhs: PieceVersion, rhs: PieceVersion) -> Bool {
        for (left, right) in zip(lhs.components, rhs.components) where left != right {
            if left.count != right.count { return left.count < right.count }
            return left < right
        }
        return false
    }
}
