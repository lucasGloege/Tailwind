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
                // Times and the note side by side when they fit; when they
                // don't (late arrivals next to "Cheapest" in the Duo's
                // column), the note goes under the times instead of
                // cutting them off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        times.fixedSize()
                        Spacer(minLength: 4)
                        note
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        times
                        note
                    }
                }
            }
            // One stop for VoiceOver, airline first (the logo tile is silent),
            // instead of six fragments with "h" and "m" read out as letters.
            // The badge above stays its own element.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
        }
        .foregroundStyle(.primary)
    }

    private var spokenLabel: String {
        var parts = [Format.airlines(flight)]
        if let number = flight.legs.first?.displayFlightNumber { parts.append(number) }
        parts.append(Format.stops(flight))
        parts.append(Format.spokenDuration(flight.durationMinutes))
        parts.append("\(BigRowMetrics.city(flight.origin ?? "")) to \(BigRowMetrics.city(flight.destination ?? ""))")
        var times = "Leaves \(flight.departure?.timeString ?? ""), arrives \(flight.arrival?.timeString ?? "")"
        if flight.arrivalDayOffset == 1 { times += " the next day" }
        if flight.arrivalDayOffset > 1 { times += " \(flight.arrivalDayOffset) days later" }
        parts.append(times)
        if showPrice {
            parts.append(Format.price(flight.price, currency: flight.currency))
            if let tag { parts.append(tag.text) } else if isPreferred { parts.append("Your airline") }
        } else if flight.isSeparateTickets {
            parts.append("Separate tickets")
        }
        return parts.joined(separator: ", ")
    }

    private var times: some View {
        DepartArriveLine(origin: flight.origin ?? "",
                         departure: flight.departure?.timeString ?? "",
                         destination: flight.destination ?? "",
                         arrival: flight.arrival?.timeString ?? "",
                         dayOffset: flight.arrivalDayOffset)
    }

    /// Beside the times: the tag, your-airline heart or per-person price.
    @ViewBuilder
    private var note: some View {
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
