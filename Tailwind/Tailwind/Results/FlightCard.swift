import FlightKit
import SwiftUI

/// One flight as a dense row: livery chip · times · airline, stops, duration · price.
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let badge { badge.padding(.leading, 44) }

            HStack(alignment: .center, spacing: 12) {
                LiveryChip(codes: chipCodes, size: 32)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                        if flight.arrivalDayOffset > 0 {
                            Text("+\(flight.arrivalDayOffset)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                    HStack(spacing: 4) {
                        Text(Format.airlines(flight))
                        if isPreferred {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8))
                                .accessibilityLabel("Your airline")
                        }
                        Text("· \(Format.stopsShort(flight)) · \(Format.duration(flight.durationMinutes))")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                if showPrice {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Format.price(flight.price, currency: flight.currency))
                            .font(.callout.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        if let tag {
                            Text(tag.text)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(tag.color)
                                .lineLimit(1)
                        } else if let each = Format.perPerson(flight.price, travelers: travelers, currency: flight.currency) {
                            Text(each)
                                .font(.caption2)
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                    }
                } else if flight.isSeparateTickets {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                        .accessibilityLabel("Separate tickets")
                }
            }
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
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
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 44)
                    }
                    row(index, item)
                }
            }
        }
    }
}
