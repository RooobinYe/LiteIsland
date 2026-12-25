import Foundation

/// Link to an exact conversation in an agent's desktop app, such as `codex://threads/<id>`.
///
/// Everything but the ID is fixed at compile time, and the ID cannot contain anything that has a
/// meaning in a URL. Session data can therefore never turn a click into some other action.
/// Deliberately not `Decodable`, which would bypass both.
public struct DeepLink: Sendable, Hashable {
    public let url: URL

    /// - Returns: `nil` if `id` is not a plain identifier.
    public init?(prefix: StaticString, id: String) {
        guard !id.isEmpty,
              id.unicodeScalars.allSatisfy({ Self.allowedInID.contains($0) }),
              let url = URL(string: "\(prefix)\(id)")
        else { return nil }
        self.url = url
    }

    private static let allowedInID = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    )
}
