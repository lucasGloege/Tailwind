import FlightKit
import SwiftUI

/// A Flighty-size row: a big airline tile, a small top line (flight number,
/// price or dates), the route as "San Francisco to Raleigh/Durham" in bold,
/// and a bottom line (times, or what a recent search was).
/// Used by the Recent and saved list and the flight results.
struct BigRow<Tile: View, Trailing: View, Bottom: View>: View {
    let tile: Tile
    let topLeading: String
    let topTrailing: Trailing
    let from: String
    let to: String
    let bottom: Bottom
    @Environment(\.dynamicTypeSize) private var typeSize

    init(topLeading: String, from: String, to: String,
         @ViewBuilder tile: () -> Tile,
         @ViewBuilder topTrailing: () -> Trailing,
         @ViewBuilder bottom: () -> Bottom) {
        self.topLeading = topLeading
        self.from = from
        self.to = to
        self.tile = tile()
        self.topTrailing = topTrailing()
        self.bottom = bottom()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            tile
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(topLeading)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    Spacer(minLength: 8)
                    topTrailing
                }
                Text("\(Text(from).fontWeight(.bold)) \(Text("to").fontWeight(.medium).foregroundStyle(Theme.secondary)) \(Text(to).fontWeight(.bold))")
                    .font(.title3)
                    .foregroundStyle(.primary)
                    // Accessibility text sizes: the whole route, however many lines.
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
                    .multilineTextAlignment(.leading)
                bottom
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

enum BigRowMetrics {
    /// Where the hairline between rows starts: past the tile.
    static let dividerInset: CGFloat = 68

    /// "Raleigh/Durham" for RDU; the code if the airport isn't known.
    static func city(_ code: String) -> String {
        Directory.airport(code)?.city ?? code
    }
}

/// The airline's logo tile, big. Two airlines split it diagonally.
struct RowAirlineTile: View {
    let codes: [String]
    var body: some View { LiveryChip(codes: codes, size: 52) }
}

/// The tile for a row that isn't one flight (a recent search).
struct SymbolTile: View {
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .frame(width: 52, height: 52)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 13.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13.5, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// "↗ SFO 8:20 AM   ↘ RDU 4:22 PM +1"
struct DepartArriveLine: View {
    let origin: String
    let departure: String
    let destination: String
    let arrival: String
    var dayOffset = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Side by side, or one above the other at accessibility text sizes,
        // where side by side would cut the times off.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            end(icon: "arrow.up.right", code: origin, time: departure, plus: 0)
            end(icon: "arrow.down.right", code: destination, time: arrival, plus: dayOffset)
        }
        .font(.subheadline)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Leaves \(origin) \(departure), arrives \(destination) \(arrival)\(dayOffset > 0 ? " the next day" : "")")
    }

    private func end(icon: String, code: String, time: String, plus: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .heavy))
                .foregroundStyle(Theme.secondary)
                .frame(width: 18, height: 18)
                .background(Theme.raised, in: Circle())
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text(code).foregroundStyle(Theme.secondary)
            Text(time).fontWeight(.semibold).monospacedDigit().foregroundStyle(.primary)
            if plus > 0 {
                Text("+\(plus)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                    .baselineOffset(6)
            }
        }
    }
}
