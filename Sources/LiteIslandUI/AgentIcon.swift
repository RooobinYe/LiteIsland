import LiteIslandCore
import SwiftUI

/// The agent's logo in its own colors.
struct AgentIcon: View {
    let agent: AgentKind
    let size: CGFloat

    private static let logos: [AgentKind: NSImage] = Dictionary(
        uniqueKeysWithValues: AgentKind.allCases.map { ($0, image(of: $0.logo)) }
    )

    var body: some View {
        Image(nsImage: Self.logos[agent] ?? NSImage())
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel(agent.displayName)
    }

    private static func image(of logo: AgentLogo) -> NSImage {
        let data: Data? = switch logo {
        case let .shapes(shapes): Data(svg(shapes).utf8)
        case let .png(base64): Data(base64Encoded: base64)
        }
        return data.flatMap { NSImage(data: $0) } ?? NSImage()
    }

    private static func svg(_ shapes: [(color: String, path: String)]) -> String {
        let paths = shapes.map { #"<path fill="\#($0.color)" d="\#($0.path)"/>"# }.joined()
        return #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">\#(paths)</svg>"#
    }
}
