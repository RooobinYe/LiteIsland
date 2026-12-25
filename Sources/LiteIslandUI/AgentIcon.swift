import LiteIslandCore
import SwiftUI

/// The agent's logo in the surrounding foreground style, or a symbol standing in for it.
struct AgentIcon: View {
    let agent: AgentKind
    let size: CGFloat

    private static let logos: [AgentKind: NSImage] = Dictionary(
        uniqueKeysWithValues: AgentKind.allCases.compactMap { agent in
            guard let path = agent.logoPath else { return nil }
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="\#(path)"/></svg>"#
            guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
            image.isTemplate = true
            return (agent, image)
        }
    )

    var body: some View {
        Group {
            if let logo = Self.logos[agent] {
                Image(nsImage: logo).resizable().scaledToFit()
            } else {
                Image(systemName: agent.symbolName).font(.system(size: size * 0.85, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(agent.displayName)
    }
}
