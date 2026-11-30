import FlightKit
import SwiftUI

/// FotMob-style brand tile for a saved trip.
struct SavedTripTile: View {
    let trip: SavedTrip
    var selecting = false
    var selected = false

    private var fg: Color { trip.soleAirline.map { AirlineBrand.textColor(for: $0) } ?? .white }
    private var bg: Color { trip.soleAirline.map { AirlineBrand.color(for: $0) } ?? Color(white: 0.28) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                if let airline = trip.mainAirline {
                    AirlineLogo(code: airline, size: 28)
                }
                Spacer()
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(fg)
                        .contentTransition(.symbolEffect(.replace))
                } else {
                    priceBlock
                }
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Text(trip.origin)
                FlightPath(stops: trip.flights.first?.stops ?? 0, tint: fg.opacity(0.6))
                Text(trip.destination)
            }
            .font(.system(size: 19, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(dates)
                .font(.caption.weight(.medium))
                .opacity(0.9)
                .padding(.top, 4)
                .lineLimit(1)
            Text(detail)
                .font(.caption2)
                .opacity(0.75)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .foregroundStyle(fg)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
        .background(bg, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .strokeBorder(.white.opacity(selected ? 0.95 : 0), lineWidth: 2.5)
        }
        .opacity(trip.isPast ? 0.6 : 1)
    }

    private var priceBlock: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(Format.price(trip.currentPrice, currency: trip.currency))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .strikethrough(trip.unavailable)
            if trip.unavailable {
                pill("Gone", color: .black.opacity(0.35))
            } else if let change = trip.priceChange {
                pill((change > 0 ? "▲ " : "▼ ") + Format.price(abs(change), currency: trip.currency),
                     color: change > 0 ? Theme.priceUp : Theme.priceDown)
            }
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color, in: Capsule())
    }

    private var dates: String {
        let dep = trip.departureDate?.displayString ?? ""
        if let ret = trip.returnDate { return "\(dep) – \(ret.displayString)" }
        return "\(dep) · One way"
    }

    private var detail: String {
        let stops = trip.flights.map { $0.stops == 0 ? "Nonstop" : "\($0.stops) stop\($0.stops > 1 ? "s" : "")" }
        let airline = trip.flights.first.map { Format.airlines($0) } ?? ""
        return ([airline] + [stops.joined(separator: " / ")]).joined(separator: " · ")
    }
}
