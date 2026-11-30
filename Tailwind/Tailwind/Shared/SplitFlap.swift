import SwiftUI

/// Departure-board letters: each character sits on its own flap and flips
/// into place, one after another. With Reduce Motion on, letters fade instead.
struct SplitFlapText: View {
    enum Style {
        /// Dark flap on a dark card (the search ticket).
        case ticket
        /// Translucent flap on top of a livery (the boarding pass).
        case onColor
        /// The departure board: near-black flap, warm-white monospaced letters.
        case board
    }

    let text: String
    var size: CGFloat = 32
    var style: Style = .ticket
    /// Change this to flip the letters again without changing them.
    var replay: Int = 0
    /// Extra wait before the first letter flips.
    var delay: Double = 0

    var body: some View {
        HStack(spacing: max(2, size * 0.08)) {
            ForEach(Array(text.enumerated()), id: \.offset) { index, character in
                FlapCell(
                    character: character,
                    size: size,
                    style: style,
                    delay: delay + Double(index) * 0.07,
                    replay: replay
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

private struct FlapCell: View {
    let character: Character
    let size: CGFloat
    let style: SplitFlapText.Style
    let delay: Double
    let replay: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var token = 0

    private var background: Color {
        switch style {
        case .ticket: Theme.raised
        case .onColor: .black.opacity(0.3)
        case .board: Theme.boardFlap
        }
    }

    private var foreground: Color {
        switch style {
        case .ticket, .onColor: .white
        case .board: Theme.boardInk
        }
    }

    var body: some View {
        Text(String(character))
            .font(.system(size: size, weight: .semibold, design: style == .board ? .monospaced : .default))
            .foregroundStyle(foreground)
            .frame(width: size * (style == .board ? 0.8 : 1.0), height: size * 1.4)
            .background(background, in: RoundedRectangle(cornerRadius: max(3, size * 0.16), style: .continuous))
            .overlay {
                Rectangle().fill(.black.opacity(0.45)).frame(height: 1)
            }
            .keyframeAnimator(initialValue: 0.0, trigger: token) { content, angle in
                content
                    .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                    .opacity(angle < -80 ? 0 : 1)
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    MoveKeyframe(-90)
                    LinearKeyframe(-90, duration: delay)
                    CubicKeyframe(12, duration: 0.28)
                    CubicKeyframe(0, duration: 0.14)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.2) : nil, value: character)
            .onAppear { flip() }
            .onChange(of: character) { flip() }
            .onChange(of: replay) { flip() }
    }

    private func flip() {
        guard !reduceMotion else { return }
        token += 1
    }
}
