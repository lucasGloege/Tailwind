import SwiftUI

/// Tailwind's design tokens: dark-first, sunset orange, SF Pro.
enum Theme {
    // MARK: Colors
    static let background = Color(hex: 0x0B0B0F)
    static let card = Color(hex: 0x17171C)
    static let raised = Color(hex: 0x2C2C33)
    static let separator = Color(hex: 0x26262D)
    static let stroke = Color(hex: 0x2A2A31)
    static let secondary = Color(hex: 0xA1A1AA)
    static let tertiary = Color(hex: 0x71717A)
    static let accent = Color(hex: 0xFF6B2C)
    static let accentSoft = Color(hex: 0xFF6B2C).opacity(0.16)
    static let warning = Color(hex: 0xFFB27A)
    static let heart = Color(hex: 0xFF5C8A)
    static let star = Color(hex: 0xFFC531)
    static let priceUp = Color(hex: 0xE5484D)
    static let priceDown = Color(hex: 0x30A46C)

    // MARK: Shape
    enum Radius {
        static let control: CGFloat = 10
        static let button: CGFloat = 14
        static let card: CGFloat = 16
        static let tile: CGFloat = 18
    }

    // MARK: Spacing
    static let screenPadding: CGFloat = 16

    // MARK: Motion
    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.82)
    static let snappy = Animation.snappy(duration: 0.28)
}

// MARK: - Surfaces

extension View {
    /// The standard dark card surface.
    func card(radius: CGFloat = Theme.Radius.card) -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Full-screen app background.
    func screenBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}

// MARK: - Buttons

/// Gentle press-down feedback for anything tappable.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

/// The big orange call-to-action.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

/// Round glass icon button used in screen headers.
struct GlassIconButton: View {
    let systemImage: String
    let label: String
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

// MARK: - Controls

/// Segmented control with a sliding pill.
struct PillSegmented<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let selected = option.value == selection
                Button {
                    withAnimation(Theme.spring) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.primary : Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.raised)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Outlined option chip ("Leave after 5 PM", "Nearby airports").
struct Chip: View {
    let title: String
    var systemImage: String?
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(active ? Theme.accent : Theme.secondary)
                }
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(active ? Theme.accentSoft : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Theme.accent.opacity(0.5) : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Spacer()
            trailing
        }
    }
}

/// Thin inset divider for rows inside a card.
struct CardDivider: View {
    var leading: CGFloat = 14

    var body: some View {
        Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, leading)
    }
}

// MARK: - Loading

/// A shimmering placeholder card shown while flights load.
struct SkeletonCard: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 7).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4).frame(width: 150, height: 14)
                RoundedRectangle(cornerRadius: 4).frame(width: 190, height: 10)
            }
            Spacer()
            RoundedRectangle(cornerRadius: 4).frame(width: 44, height: 16)
        }
        .foregroundStyle(Theme.raised)
        .padding(14)
        .card()
        .overlay {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.06), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: phase * geo.size.width)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
        .onAppear {
            withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { phase = 1.4 }
        }
    }
}

// MARK: - Zoom transitions (card → trip summary)

extension EnvironmentValues {
    @Entry var zoomNamespace: Namespace.ID? = nil
}

private struct ZoomSource: ViewModifier {
    @Environment(\.zoomNamespace) private var ns
    let id: String

    func body(content: Content) -> some View {
        if let ns {
            content.matchedTransitionSource(id: id, in: ns) { $0.clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)) }
        } else {
            content
        }
    }
}

private struct ZoomDestination: ViewModifier {
    @Environment(\.zoomNamespace) private var ns
    let id: String

    func body(content: Content) -> some View {
        if let ns {
            content.navigationTransition(.zoom(sourceID: id, in: ns))
        } else {
            content
        }
    }
}

extension View {
    /// Marks a card as the place a trip summary zooms out of.
    func zoomSource(id: String) -> some View { modifier(ZoomSource(id: id)) }
    /// Zooms this screen in from the card with the same id.
    func zoomDestination(id: String) -> some View { modifier(ZoomDestination(id: id)) }
}

// MARK: - Staggered appear

private struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                withAnimation(Theme.spring.delay(Double(min(index, 10)) * 0.035)) { shown = true }
            }
    }
}

extension View {
    /// Fades and lifts a list item in, slightly after the one before it.
    func staggeredAppear(index: Int) -> some View { modifier(StaggeredAppear(index: index)) }
}
