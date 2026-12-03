import FlightKit
import SwiftUI

/// A watched trip on Trips, in the same Flighty-size row as results and
/// the Search list: airline tile · dates and price · "San Francisco to
/// Raleigh/Durham" · the outbound's times.
struct SavedTripRow: View {
    let trip: SavedTrip

    var body: some View {
        let outbound = trip.flights.first
        BigRow(topLeading: topLine,
               from: BigRowMetrics.city(trip.origin),
               to: BigRowMetrics.city(trip.destination)) {
            RowAirlineTile(codes: [trip.mainAirline ?? ""])
        } topTrailing: {
            HStack(spacing: 6) {
                Text(Format.price(trip.currentPrice, currency: trip.currency))
                    .font(.headline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .strikethrough(trip.unavailable)
                    .foregroundStyle(.primary)
                change
            }
            .lineLimit(1)
        } bottom: {
            if let departure = outbound?.departure?.timeString, let arrival = outbound?.arrival?.timeString {
                DepartArriveLine(origin: trip.origin, departure: departure,
                                 destination: trip.destination, arrival: arrival,
                                 dayOffset: outbound?.arrivalDayOffset ?? 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Dec 20 – Dec 27 · 2 travelers"
    private var topLine: String {
        let dep = trip.departureDate?.shortString ?? ""
        var parts = [trip.returnDate.map { "\(dep) – \($0.shortString)" } ?? "\(dep) · One way"]
        if trip.query.passengers.total > 1 { parts.append(trip.query.passengers.shortSummary) }
        if trip.query.cabin != .economy { parts.append(trip.query.cabin.title) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var change: some View {
        if trip.unavailable {
            Text("Gone").font(.subheadline.weight(.medium)).foregroundStyle(Theme.tertiary)
        } else if let change = trip.priceChange {
            Text((change > 0 ? "▲ " : "▼ ") + Format.price(abs(change), currency: trip.currency))
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(change > 0 ? Theme.priceUp : Theme.priceDown)
        }
    }
}
