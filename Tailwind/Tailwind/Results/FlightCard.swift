import FlightKit
import SwiftUI

/// One flight as a compact card: logo · times · flight path · airline/duration/stops · price.
struct FlightCard: View {
    let flight: Flight
    var ranking: RankedFlight? = nil
    var isCheapest = false
    var showPrice = true
    /// Optional line above the card content (e.g. nearby-airport savings).
    var badge: AnyView? = nil

    @Environment(UserPrefs.self) private var prefs

    private var isPreferred: Bool {
        ranking?.isPreferred ?? prefs.settings.airlinePreference.isPreferred(flight)
    }

    private var isBoosted: Bool { ranking?.isBoosted == true }

    private var logoCode: String? { flight.primaryAirlineCode ?? flight.legs.first?.airlineCode }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let badge { badge }

            if isBoosted {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill").font(.system(size: 10))
                    Text("Your airline")
                    if let premium = ranking?.premium {
                        Text("· +\(Format.price(premium, currency: flight.currency))")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.secondary)
            }

            HStack(alignment: .top, spacing: 12) {
                if let logoCode {
                    AirlineLogo(code: logoCode, size: 28)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                            .font(.callout.weight(.semibold))
                        if flight.arrivalDayOffset > 0 {
                            Text("+\(flight.arrivalDayOffset)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                    FlightPath(stops: flight.stops, from: flight.origin, to: flight.destination)
                        .frame(maxWidth: 200)
                        .padding(.vertical, 4)

                    HStack(spacing: 4) {
                        Text(Format.airlines(flight))
                        if isPreferred && !isBoosted {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                                .accessibilityLabel("Your airline")
                        }
                        Text("· \(Format.duration(flight.durationMinutes)) · \(Format.stopsShort(flight))")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                if showPrice {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(Format.price(flight.price, currency: flight.currency))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(isCheapest ? Theme.accent : Color.primary)
                            .contentTransition(.numericText())
                        if isCheapest {
                            Text("Cheapest")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                }
            }

            if flight.isSeparateTickets {
                Label("Separate tickets", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.warning)
                    .padding(.leading, 40)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, Theme.cardPadding)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
