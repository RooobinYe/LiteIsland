import SwiftUI

extension AttributedString {
    /// A prompt, which is a single line. Only its inline Markdown counts, and links are plain text.
    init(prompt: String) {
        let options = MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        self = (try? AttributedString(preservingLiteralsIn: prompt, options: options)) ?? AttributedString(prompt)
        self.link = nil
        self.imageURL = nil
    }

    /// Makes inline Markdown visible at a single text size:
    ///
    /// - Code is monospaced and orange.
    /// - Bold text is semibold.
    /// - Emphasized text is slanted. Chinese has no italics, so it gets a medium weight there.
    /// - Struck text recedes.
    func styled(isProminent: Bool) -> AttributedString {
        var result = self
        for (intent, range) in runs[\.inlinePresentationIntent] {
            guard let intent else { continue }
            if intent.contains(.code) {
                result[range].foregroundColor = .highlight.opacity(isProminent ? 1 : 0.7)
            }
            if intent.contains(.emphasized), !intent.contains(.stronglyEmphasized),
               self[range].characters.contains(where: { $0.columns == 2 }) {
                result[range].inlinePresentationIntent = intent.subtracting(.emphasized)
                result[range].font = .system(size: IslandMetrics.textSize, weight: .medium)
            }
            if intent.contains(.strikethrough) {
                result[range].foregroundColor = .secondary
            }
        }
        return result
    }
}

extension Color {
    /// Marks code and the start of a prompt.
    static let highlight = Color(red: 0.96, green: 0.65, blue: 0.42)
}
