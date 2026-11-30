import FlightKit
import SwiftUI

/// A saved trip: the main airline's livery on top, the price underneath.
struct SavedTripTile: View {
    let trip: SavedTrip
    var selecting = false
    var selected = false

    private var airline: String { trip.mainAirline ?? "" }
    private var fg: Color { Livery.foreground(for: airline) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                LiveryView(code: airline, logoSize: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(dates)
                        .font(.caption2.weight(.medium))
                        .opacity(0.9)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(trip.origin) → \(trip.destination)")
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(fg)
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(.white, selected ? Theme.accent : .black.opacity(0.35))
                        .contentTransition(.symbolEffect(.replace))
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .topTrailing)
                }
            }
            .frame(height: 96)
            .clipped()

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.price(trip.currentPrice, currency: trip.currency))
                        .font(.headline)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .strikethrough(trip.unavailable)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                change
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0x141418))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1)
        }
        .opacity(trip.isPast ? 0.6 : 1)
    }

    @ViewBuilder
    private var change: some View {
        if trip.unavailable {
            Text("Gone").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
        } else if let change = trip.priceChange {
            Text((change > 0 ? "▲ " : "▼ ") + Format.price(abs(change), currency: trip.currency))
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(change > 0 ? Theme.priceUp : Theme.priceDown)
        } else if trip.lastChecked != nil {
            Text("Same").font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
        }
    }

    private var dates: String {
        let dep = trip.departureDate?.shortString ?? ""
        if let ret = trip.returnDate { return "\(dep) – \(ret.shortString)" }
        return "\(dep) · One way"
    }

    private var detail: String {
        let airlines = trip.flights.flatMap(\.airlineCodes)
        var seen = Set<String>()
        var parts = airlines.filter { seen.insert($0).inserted }.prefix(2).map { AirlineBrand.name(for: $0) }
        if trip.query.passengers.total > 1 { parts.append(trip.query.passengers.shortSummary) }
        if trip.query.cabin != .economy { parts.append(trip.query.cabin.title) }
        return parts.joined(separator: " · ")
    }
}
