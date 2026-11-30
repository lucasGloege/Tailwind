import FlightKit
import SwiftUI

/// One flight as a compact card: logo · times · airline/duration/stops · price.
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
                    Image(systemName: "heart.fill")
                    Text("Your airline")
                    if let premium = ranking?.premium {
                        Text("· +\(Format.price(premium, currency: flight.currency))")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.heart)
            }

            HStack(spacing: 10) {
                if let logoCode {
                    AirlineLogo(code: logoCode, size: 28)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                            .font(.callout.weight(.semibold))
                        if flight.arrivalDayOffset > 0 {
                            Text("+\(flight.arrivalDayOffset)")
                                .font(.caption2.bold())
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                    HStack(spacing: 3) {
                        Text(Format.airlines(flight))
                        if isPreferred && !isBoosted {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Theme.heart)
                                .accessibilityLabel("Your airline")
                        }
                        Text("· \(Format.duration(flight.durationMinutes)) · \(Format.stopsShort(flight))")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 6)

                if showPrice {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Format.price(flight.price, currency: flight.currency))
                            .font(.headline)
                            .contentTransition(.numericText())
                        if isCheapest {
                            Text("Cheapest")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }

            if flight.isSeparateTickets {
                Label("Separate tickets", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.warning)
                    .padding(.leading, 38)
            }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .overlay {
            if isCheapest {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.accent, lineWidth: 1.5)
            }
        }
    }
}
