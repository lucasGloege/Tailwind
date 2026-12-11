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
    static let hairline = Color.white.opacity(0.08)
    /// Sunset orange. Reserved for the main action, the selection and the one price that matters.
    static let accent = Color(hex: 0xFF6B2C)
    static let accentSoft = Color(hex: 0xFF6B2C).opacity(0.16)
    /// Amber, distinct from the accent, for things that need care (tight layovers, separate tickets).
    static let warning = Color(hex: 0xE3A63A)
    static let warningSoft = Color(hex: 0xE3A63A).opacity(0.14)
    static let priceUp = Color(hex: 0xE5484D)
    static let priceDown = Color(hex: 0x4CC38A)

    // MARK: Paper (the boarding pass)
    static let paper = Color(hex: 0xF2EFE8)
    static let ink = Color(hex: 0x16161A)
    static let paperSecondary = Color(hex: 0x77736A)
    static let paperHairline = Color(hex: 0xDDD8CC)
    static let paperRule = Color(hex: 0xC9C4B8)
    static let paperPriceDown = Color(hex: 0x1F7A4D)
    static let paperPriceUp = Color(hex: 0xB42318)

    // MARK: The departure board
    static let board = Color(hex: 0x050505)
    static let boardFlap = Color(hex: 0x16140F)
    static let boardInk = Color(hex: 0xF3E9D2)
    static let boardSecondary = Color(hex: 0xB8AE98)
    static let boardMuted = Color(hex: 0x7D7563)
    static let boardAmber = Color(hex: 0xFFB000)
    static let boardUp = Color(hex: 0xFF6B5B)
    static let boardDown = Color(hex: 0x5BD08F)

    // MARK: Shape
    enum Radius {
        static let control: CGFloat = 12
        static let button: CGFloat = 12
        static let card: CGFloat = 16
        static let tile: CGFloat = 16
    }

    // MARK: Spacing (4pt grid)
    static let screenPadding: CGFloat = 16
    static let cardPadding: CGFloat = 16
    static let rowHeight: CGFloat = 44

    // MARK: Motion — springs with no overshoot
    // Real springs, not fixed-time curves: when a change lands mid-move
    // (two taps in a row, a sort switched while rows are still moving) a
    // spring carries on from the speed it's at, where a curve restarted
    // from a standstill and stuttered. Zero bounce keeps the calm look.
    /// Entrances, layout changes, sheets.
    static let spring = Animation.spring(duration: 0.38, bounce: 0)
    /// Press feedback and toggles.
    static let snappy = Animation.spring(duration: 0.2, bounce: 0)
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
    var scale: CGFloat = 0.98

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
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
            .frame(height: 48)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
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
        // Interactive glass presses on its own; PressableStyle's scale on
        // top made the glass update twice a frame.
        .buttonStyle(.plain)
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
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let selected = option.value == selection
                Button {
                    withAnimation(Theme.spring) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? Color.primary : Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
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
        .padding(4)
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
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(active ? Color.primary : Theme.secondary)
                }
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Color.primary : Theme.secondary)
            .pill(height: 32, leadingIcon: systemImage == nil ? nil : 14)
            .background(active ? Theme.raised : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Theme.hairline : Theme.stroke, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Section label for dense lists: title on the left, a quiet note on the right.
struct ListSectionHeader: View {
    let title: String
    var note: String? = nil
    /// A small text button at the end ("Clear").
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.footnote.weight(.semibold))
            Spacer()
            if let note {
                Text(note).font(.caption).foregroundStyle(Theme.secondary)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 6)
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            trailing
        }
    }
}

/// Thin inset divider for rows inside a card.
struct CardDivider: View {
    var leading: CGFloat = 16

    var body: some View {
        Rectangle().fill(Theme.separator).frame(height: 1).padding(.leading, leading)
    }
}

// MARK: - Loading

/// A shimmering placeholder row shown while flights load, shaped like a
/// BigRow (logo tile, flight-number line with price, "City to City",
/// times line) so the results land where the placeholders were.
struct SkeletonCard: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            RoundedRectangle(cornerRadius: 52 * 0.26, style: .continuous)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    RoundedRectangle(cornerRadius: 4).frame(width: 140, height: 12)
                    Spacer(minLength: 8)
                    RoundedRectangle(cornerRadius: 4).frame(width: 56, height: 16)
                }
                RoundedRectangle(cornerRadius: 5).frame(width: 230, height: 20)
                RoundedRectangle(cornerRadius: 4).frame(width: 190, height: 12)
            }
        }
        .foregroundStyle(Theme.raised)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            GeometryReader { geo in
                LinearGradient(colors: [.clear, .white.opacity(0.06), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: phase * geo.size.width)
            }
            .mask {
                // Shine only on the shapes, not the gaps between them.
                HStack(alignment: .center, spacing: 16) {
                    RoundedRectangle(cornerRadius: 52 * 0.26, style: .continuous).frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            RoundedRectangle(cornerRadius: 4).frame(width: 140, height: 12)
                            Spacer(minLength: 8)
                            RoundedRectangle(cornerRadius: 4).frame(width: 56, height: 16)
                        }
                        RoundedRectangle(cornerRadius: 5).frame(width: 230, height: 20)
                        RoundedRectangle(cornerRadius: 4).frame(width: 190, height: 12)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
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
    @State private var shown: Bool

    /// Only the first six stagger in. Rows further down are already there:
    /// in a lazy list they're built as they scroll into view, and fading
    /// each one in late made the list look like it lagged your finger.
    static var staggered: Int { 6 }

    init(index: Int) {
        self.index = index
        _shown = State(initialValue: index >= Self.staggered)
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 8)
            .onAppear {
                guard !shown else { return }
                withAnimation(Theme.spring.delay(Double(index) * 0.05)) { shown = true }
            }
    }
}

extension View {
    /// Fades and lifts a list item in, slightly after the one before it.
    func staggeredAppear(index: Int) -> some View { modifier(StaggeredAppear(index: index)) }
}


// MARK: - Signature: the flight path

/// Tailwind's one signature detail: a thin route line with a dot per stop.
/// Used on result cards, the boarding pass and saved tiles — nowhere else.
struct FlightPath: View {
    let stops: Int
    var from: String? = nil
    var to: String? = nil
    var tint: Color = Theme.tertiary
    var labelColor: Color = Theme.secondary
    var showsPlane = false

    var body: some View {
        HStack(spacing: 8) {
            if let from {
                Text(from)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(labelColor)
            }
            ZStack {
                Capsule().fill(tint.opacity(0.5)).frame(height: 1.5)
                HStack(spacing: 0) {
                    Circle().fill(tint).frame(width: 4, height: 4)
                    Spacer(minLength: 0)
                    ForEach(0..<max(stops, 0), id: \.self) { _ in
                        Circle()
                            .strokeBorder(tint, lineWidth: 1.5)
                            .background(Circle().fill(Theme.card))
                            .frame(width: 8, height: 8)
                        Spacer(minLength: 0)
                    }
                    if showsPlane {
                        Image(systemName: "airplane")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tint)
                    } else {
                        Circle().fill(tint).frame(width: 4, height: 4)
                    }
                }
            }
            .frame(height: 12)
            if let to {
                Text(to)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(labelColor)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stops == 0 ? "Nonstop" : "\(stops) stop\(stops == 1 ? "" : "s")")
    }
}

// MARK: - Ticket tear

/// Dashed tear line with half-circle notches, for ticket-style cards.
struct TicketTear: View {
    /// The color behind the ticket, showing through the notches.
    var notch: Color = Theme.background
    var stroke: Color = Theme.raised

    var body: some View {
        ZStack {
            TearLine()
                .stroke(stroke, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(height: 1)
                .padding(.horizontal, 16)
            HStack {
                Circle().fill(notch).frame(width: 16, height: 16).offset(x: -8)
                Spacer()
                Circle().fill(notch).frame(width: 16, height: 16).offset(x: 8)
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    private struct TearLine: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

// MARK: - Wide screens (iPhone Duo)

extension Theme {
    /// Comfortable reading width for single-column screens on wide displays.
    static let readableWidth: CGFloat = 640
    /// Gap between the two columns on wide screens.
    static let columnGap: CGFloat = 48
    /// Grid that shows 2 tiles on a phone and 3–4 on iPhone Duo.
    static let tileColumns = [GridItem(.adaptive(minimum: 152), spacing: 12)]
}

// MARK: - Pills

extension View {
    /// Sizes a label for a capsule so it looks even, not just measures even.
    /// A round end holds less than a square corner (r × (1 − π/4) less), so
    /// text next to one gets that much more room. An icon at the leading
    /// edge sits concentric with the round end instead: its padding matches
    /// the gap above and below it.
    func pill(height: CGFloat, padding: CGFloat = 12, leadingIcon iconSize: CGFloat? = nil) -> some View {
        let roundEnd = height / 2 * (1 - .pi / 4)
        let leading = iconSize.map { max(4, (height - $0) / 2) } ?? padding + roundEnd
        return self
            .padding(.leading, leading)
            .padding(.trailing, padding + roundEnd)
            .frame(height: height)
    }
}
