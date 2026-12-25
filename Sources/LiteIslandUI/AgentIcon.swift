import LiteIslandCore
import SwiftUI

/// The agent's logo in its own colors, or a symbol in the surrounding style standing in for it.
struct AgentIcon: View {
    let agent: AgentKind
    let size: CGFloat

    private static let logos: [AgentKind: NSImage] = Dictionary(
        uniqueKeysWithValues: AgentKind.allCases.compactMap { agent in
            if let image = agent.logoImage { return NSImage(data: image).map { (agent, $0) } }
            guard let logo = agent.logo else { return nil }
            let paths = ([logo] + logo.others).map { #"<path fill="\#($0.color)" d="\#($0.path)"/>"# }.joined()
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">\#(paths)</svg>"#
            return NSImage(data: Data(svg.utf8)).map { (agent, $0) }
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
