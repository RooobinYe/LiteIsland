import SwiftUI

/// Snow that falls behind the content of the open island, and the button in the bar that turns it
/// on and off. The choice is remembered and applies to every display.
public struct SnowBackdrop: View {
    private let barHeight: CGFloat
    @AppStorage("showsSnow") private var showsSnow = true

    /// - Parameter barHeight: Height of the strip beside the notch, which the button is centered in.
    public init(barHeight: CGFloat) {
        self.barHeight = barHeight
    }

    public var body: some View {
        SnowBackdropContent(barHeight: barHeight, showsSnow: $showsSnow)
    }
}

/// The backdrop for a given choice.
struct SnowBackdropContent: View {
    let barHeight: CGFloat
    @Binding var showsSnow: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if showsSnow {
                SnowfallView().transition(.opacity)
            }
            Toggle(isOn: $showsSnow.animation(.easeOut(duration: 0.2))) {
                Label("Snow", systemImage: "snowflake")
            }
            .toggleStyle(BarToggleStyle())
            .frame(height: barHeight)
            // Lines the symbol, not its larger click target, up with the text of the rows.
            .padding(.trailing, IslandMetrics.listInset + IslandMetrics.rowPadding - BarToggleStyle.inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}

/// A bare symbol: white while on, muted while off, and on a row's highlight under the pointer.
private struct BarToggleStyle: ToggleStyle {
    /// Space around the symbol that can be clicked as well.
    static let inset: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        BarToggle(configuration: configuration)
    }

    private struct BarToggle: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                configuration.label
                    .labelStyle(.iconOnly)
                    .font(.system(size: IslandMetrics.textSize, weight: .medium))
                    .foregroundStyle(configuration.isOn ? Color.white : Color.secondary)
                    .padding(.horizontal, inset)
                    .frame(height: 22)
                    .background(shape.fill(.quaternary).opacity(isHovered ? 1 : 0))
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
            }
        }

        private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 6, style: .continuous) }
    }
}

/// Draws the snowfall. It only exists while the island is open, and so does its timer.
private struct SnowfallView: View {
    /// Flakes hop from cell to cell a few times per second, so more frames would show nothing new.
    private static let frameDuration = Duration.seconds(1) / 15

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var date = Date.now

    var body: some View {
        Canvas { canvas, size in
            var (small, large) = (Path(), Path())
            for flake in Snowfall.flakes(at: date.timeIntervalSinceReferenceDate, in: size) {
                let diameter = flake.isLarge ? 2.5 : 1.5
                let dot = CGRect(origin: flake.position, size: .zero).insetBy(dx: -diameter / 2, dy: -diameter / 2)
                if flake.isLarge { large.addEllipse(in: dot) } else { small.addEllipse(in: dot) }
            }
            canvas.fill(small, with: .color(.white.opacity(0.35)))
            canvas.fill(large, with: .color(.white.opacity(0.5)))
        }
        // Not a `TimelineView`: at the same frame rate, that takes more than twice the CPU time.
        .task(id: reduceMotion) {
            while !reduceMotion, !Task.isCancelled {
                date = .now
                try? await Task.sleep(for: Self.frameDuration)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Snow on a grid of dots, as on a pixel display. A pure function of time, so nothing has to be
/// kept between frames, and a resizing island only reveals more or less of it.
enum Snowfall {
    struct Flake: Equatable {
        var position: CGPoint
        var isLarge: Bool
    }

    static let cell: CGFloat = 7
    /// Covers the largest island. Flakes start over at the top after falling through all rows.
    private static let columns = 84
    private static let rows = 80
    /// About one cell in 50 holds a flake.
    private static let count = columns * rows / 50

    static func flakes(at time: TimeInterval, in size: CGSize) -> [Flake] {
        (0..<count).compactMap { index in
            var random = SplitMix64(state: UInt64(index))
            let isLarge = Int.random(in: 0..<4, using: &random) == 0
            // In rows per second. Large flakes seem closer, and therefore fall faster.
            let speed = Double.random(in: isLarge ? 5...7 : 3...5, using: &random)
            let phase = Double.random(in: 0..<Double(rows), using: &random)
            let distance = Int(time * speed + phase)
            let (fall, row) = distance.quotientAndRemainder(dividingBy: rows)

            // Every fall takes another column, and sways around it.
            var fallRandom = SplitMix64(state: UInt64(fall * count + index))
            let column = Int.random(in: 0..<columns, using: &fallRandom)
            let sway = Int((1.5 * sin(Double(row) / 7 + phase)).rounded())

            let position = CGPoint(x: (CGFloat(column + sway) + 0.5) * cell, y: (CGFloat(row) + 0.5) * cell)
            guard CGRect(origin: .zero, size: size).contains(position) else { return nil }
            return Flake(position: position, isLarge: isLarge)
        }
    }
}

/// Unlike the system's generator, this one repeats its numbers for the same state.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

#Preview {
    @Previewable @State var showsSnow = true
    SnowBackdropContent(barHeight: 32, showsSnow: $showsSnow)
        .frame(width: 580, height: 240)
        .background(.black)
        .environment(\.colorScheme, .dark)
}
