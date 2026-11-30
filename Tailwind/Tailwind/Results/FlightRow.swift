import FlightKit
import SwiftUI

struct FlightRow: View {
    let flight: Flight
    var showPrice = true

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(flight.departure?.timeString ?? "") – \(flight.arrival?.timeString ?? "")")
                        .font(.headline)
                    if flight.arrivalDayOffset > 0 {
                        Text("+\(flight.arrivalDayOffset)")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }
                }
                Text(Format.airlines(flight))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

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
