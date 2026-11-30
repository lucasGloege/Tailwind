import FlightKit
import SwiftUI

struct FlightRow: View {
    let flight: Flight
    var showPrice = true
    /// Preferred-airline info from ranking, when available.
    var ranking: RankedFlight? = nil

    @Environment(UserPrefs.self) private var prefs

    private var isPreferred: Bool {
        ranking?.isPreferred ?? prefs.settings.airlinePreference.isPreferred(flight)
    }

    private var logoCode: String? { flight.primaryAirlineCode ?? flight.legs.first?.airlineCode }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let logoCode {
                AirlineLogo(code: logoCode, size: 34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.5)
                    )
            }
            VStack(alignment: .leading, spacing: 4) {
                if let ranking, ranking.isBoosted {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                        Text("Your airline")
                        if let premium = ranking.premium {
                            Text("· +\(Format.price(premium, currency: flight.currency))")
                        }
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.pink)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                        .font(.headline)
                    if flight.arrivalDayOffset > 0 {
                        Text("+\(flight.arrivalDayOffset)")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }
                }
                HStack(spacing: 4) {
                    Text(Format.airlines(flight))
                        .lineLimit(1)
                    if isPreferred && ranking?.isBoosted != true {
                        Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)

                let aircraft = flight.legs.compactMap(\.aircraft)
                if !aircraft.isEmpty {
                    Text(aircraft.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if flight.isSeparateTickets {
                    Label("Separate tickets", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                if showPrice {
                    Text(Format.price(flight.price, currency: flight.currency))
                        .font(.headline)
                        .foregroundStyle(.green)
                }
                Text(Format.duration(flight.durationMinutes))
                    .font(.subheadline)
                Text(flight.stops == 0 ? "Nonstop" : "\(flight.stops) stop\(flight.stops > 1 ? "s" : "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !flight.layovers.isEmpty {
                    Text(flight.layovers.map(\.airport).joined(separator: ", "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
