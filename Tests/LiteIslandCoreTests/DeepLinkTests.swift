import Testing
@testable import LiteIslandCore

@Suite("DeepLink")
struct DeepLinkTests {
    @Test("appends a plain ID to the fixed prefix")
    func plainID() {
        #expect(DeepLink(prefix: "codex://threads/", id: "local_019B-4f")?.url.absoluteString
            == "codex://threads/local_019B-4f")
    }

    @Test("rejects anything with a meaning in a URL", arguments: [
        "", "a/b", "..", "a?b=c", "a&b", "a#b", "a%2Fb", "a b", "a\nb", "ä",
    ])
    func unsafeID(id: String) {
        #expect(DeepLink(prefix: "codex://threads/", id: id) == nil)
    }
}
