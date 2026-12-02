import FlightKit
import SwiftUI

/// One flight as a Flighty-size row: airline tile · "UA 481 · Nonstop · 5h 2m" and price ·
/// "San Francisco to Raleigh/Durham" · departure and arrival times.
/// Rows sit on the page between hairlines; the list draws the hairlines.
struct FlightCard: View {
    let flight: Flight
    var ranking: RankedFlight? = nil
    var isCheapest = false
    var showPrice = true
    /// Optional line above the row (e.g. nearby-airport savings).
    var badge: AnyView? = nil

    @Environment(UserPrefs.self) private var prefs
    @Environment(\.travelerCount) private var travelers

    private var isPreferred: Bool {
        ranking?.isPreferred ?? prefs.settings.airlinePreference.isPreferred(flight)
    }

    private var chipCodes: [String] {
        let codes = flight.airlineCodes
        if let primary = flight.primaryAirlineCode, !codes.contains(primary) { return [primary] }
        return Array(codes.prefix(2))
    }

    /// "UA 481 · Nonstop", or "UA 481 + 1 · 1 stop" for connections.
    private var topLine: String {
        var number = flight.legs.first?.displayFlightNumber ?? Format.airlines(flight)
        if flight.legs.count > 1 { number += " +\(flight.legs.count - 1)" }
        return "\(number) · \(Format.stopsShort(flight)) · \(Format.duration(flight.durationMinutes))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let badge { badge.padding(.leading, BigRowMetrics.dividerInset).padding(.top, 10) }

            BigRow(topLeading: topLine,
                   from: BigRowMetrics.city(flight.origin ?? ""),
                   to: BigRowMetrics.city(flight.destination ?? "")) {
                RowAirlineTile(codes: chipCodes)
            } topTrailing: {
                if showPrice {
                    Text(Format.price(flight.price, currency: flight.currency))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                } else if flight.isSeparateTickets {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                        .accessibilityLabel("Separate tickets")
                }
            } bottom: {
                HStack(spacing: 8) {
                    DepartArriveLine(origin: flight.origin ?? "",
                                     departure: flight.departure?.timeString ?? "",
                                     destination: flight.destination ?? "",
                                     arrival: flight.arrival?.timeString ?? "",
                                     dayOffset: flight.arrivalDayOffset)
                    Spacer(minLength: 4)
                    if showPrice {
                        if let tag {
                            Text(tag.text)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(tag.color)
                                .lineLimit(1)
                        } else if isPreferred {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundStyle(Theme.secondary)
                                .accessibilityLabel("Your airline")
                        } else if let each = Format.perPerson(flight.price, travelers: travelers, currency: flight.currency) {
                            Text(each)
                                .font(.caption)
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .foregroundStyle(.primary)
    }

    /// The one short note under the price, most important first.
    private var tag: (text: String, color: Color)? {
        if flight.isSeparateTickets { return ("Separate tickets", Theme.warning) }
        if flight.layovers.contains(where: \.changeOfAirport) { return ("Airport change", Theme.warning) }
        if isCheapest { return ("Cheapest", Theme.accent) }
        if ranking?.isBoosted == true, let premium = ranking?.premium, premium > 0 {
            return ("+\(Format.price(premium, currency: flight.currency)) · yours", Theme.secondary)
        }
        return nil
    }
}

/// A list of rows separated by hairlines.
struct HairlineList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Int, Item) -> Row

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                VStack(spacing: 0) {
                    if index > 0 {
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, BigRowMetrics.dividerInset)
                    }
                    row(index, item)
                }
            }
        }
    }
}
