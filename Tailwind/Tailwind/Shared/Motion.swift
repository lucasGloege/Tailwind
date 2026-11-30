import SwiftUI

/// A single bright sweep across a view, e.g. a saved tile whose price dropped.
struct Shimmer: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay {
                if active && !reduceMotion {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.28), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .rotationEffect(.degrees(20))
                            .offset(x: phase * geo.size.width * 1.5)
                            .blendMode(.plusLighter)
                    }
                    .allowsHitTesting(false)
                    .clipped()
                    .onAppear {
                        phase = -1
                        withAnimation(.easeInOut(duration: 1.1).delay(0.4)) { phase = 1 }
                    }
                }
            }
    }
}

extension View {
    func shimmer(_ active: Bool) -> some View { modifier(Shimmer(active: active)) }
}

/// A small plane taking off along a runway line while prices refresh.
struct TakeoffIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0.5 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            GeometryReader { geo in
                let w = geo.size.width
                // Rolls along, then lifts off over the last 40%.
                let lift = max(0, (t - 0.6) / 0.4)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.hairline).frame(height: 1).offset(y: 6)
                    Image(systemName: "airplane")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(-18 * lift))
                        .offset(x: (w - 14) * t, y: -10 * lift * lift)
                        .opacity(t > 0.92 ? (1 - t) / 0.08 : 1)
                }
            }
        }
        .frame(height: 16)
        .accessibilityLabel("Checking prices")
    }
}
