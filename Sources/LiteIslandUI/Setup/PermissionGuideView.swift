import AppKit
import SwiftUI

/// Instructions for one permission, shown beside the System Settings window.
public struct PermissionGuide: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        /// Markdown. Strong parts name what to click.
        public var text: String
        /// Offers the app's icon for dragging into a file dialog.
        public var offersApp: Bool

        public init(_ text: String, offersApp: Bool = false) {
            self.text = text
            self.offersApp = offersApp
        }
    }

    public var title: String
    public var steps: [Step]
    /// Index of the step the user is at.
    public var current: Int

    public init(title: String, steps: [Step], current: Int) {
        self.title = title
        self.steps = steps
        self.current = current
    }
}

public struct PermissionGuideView: View {
    public static let width: CGFloat = 300

    private let guide: PermissionGuide
    private let app: URL
    private let onDrop: () -> Void
    private let onBack: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    /// - Parameters:
    ///   - app: The app bundle to offer for dragging.
    ///   - onDrop: The app was dragged to a place that accepts it.
    public init(
        guide: PermissionGuide, app: URL, onDrop: @escaping () -> Void, onBack: @escaping () -> Void
    ) {
        self.guide = guide
        self.app = app
        self.onDrop = onDrop
        self.onBack = onBack
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left").frame(width: 28, height: 28)
                }
                .buttonStyle(SetupButtonStyle(isCompact: true))
                .accessibilityLabel("Back")
                Text(guide.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }
            .padding(12)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                    row(step, number: index + 1, isCurrent: index == guide.current)
                }
            }
            .padding(10)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.smooth(duration: 0.3), value: guide)
        .background(SetupMetrics.background(colorScheme), in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    private func row(_ step: PermissionGuide.Step, number: Int, isCurrent: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isCurrent ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: 24, height: 24)
                .background(isCurrent ? AnyShapeStyle(.blue) : AnyShapeStyle(.primary.opacity(0.1)), in: .circle)
            VStack(alignment: .leading, spacing: 8) {
                Text(Self.styled(step.text))
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if step.offersApp { AppTile(app: app, onDrop: onDrop) }
            }
            .padding(.top, 4)
        }
        .padding(8)
        .background(.blue.opacity(isCurrent ? 0.16 : 0), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// Lets the names of buttons stand out from the words around them.
    private static func styled(_ markdown: String) -> AttributedString {
        var text = (try? AttributedString(markdown: markdown)) ?? AttributedString(markdown)
        for run in text.runs {
            let isName = run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
            text[run.range].foregroundColor = isName ? .primary : .secondary
            text[run.range].inlinePresentationIntent = nil
            if isName { text[run.range].font = .system(size: 13, weight: .medium) }
        }
        return text
    }
}
