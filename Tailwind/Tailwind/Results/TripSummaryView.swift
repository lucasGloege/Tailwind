import FlightKit
import SwiftUI

/// The chosen itinerary with full leg detail and a Book button.
struct TripSummaryView: View {
    let query: FlightQuery
    /// One flight for one-way; outbound + return for round trip.
    let flights: [Flight]

    @Environment(\.openURL) private var openURL
    @Environment(LibraryStore.self) private var library

    private var isSaved: Bool { library.isSaved(flights) }

    /// The last pick carries the trip total (return prices are round-trip totals).
    private var total: Flight? { flights.last }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.price(total?.price, currency: total?.currency ?? query.currency))
                        .font(.largeTitle.bold())
                    Text(flights.count > 1 ? "Round trip total" : "One way")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            ForEach(Array(flights.enumerated()), id: \.offset) { index, flight in
                Section {
                    ForEach(Array(flight.legs.enumerated()), id: \.offset) { legIndex, leg in
                        LegView(leg: leg)
                        if legIndex < flight.layovers.count {
                            LayoverView(layover: flight.layovers[legIndex])
                        }
                    }
                    if flight.isSeparateTickets {
                        Label {
                            Text("Separate tickets. If you miss a connection, the next airline isn't required to rebook you.")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        .font(.footnote)
                    }
                } header: {
                    Text(header(index: index, flight: flight))
                }
            }

            Section {
                Button {
                    openURL(flightClient.bookingURL(for: flights, query: query))
                } label: {
                    Label("Book on Google Flights", systemImage: "arrow.up.right.square")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Your trip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSaved ? "Saved" : "Save", systemImage: isSaved ? "star.fill" : "star") {
                    withAnimation(.snappy) { library.toggle(query: query, flights: flights) }
                }
                .tint(.yellow)
                .symbolEffect(.bounce, value: isSaved)
                .sensoryFeedback(.success, trigger: isSaved)
            }
        }
    }

    private func header(index: Int, flight: Flight) -> String {
        let label = flights.count > 1 ? (index == 0 ? "Outbound" : "Return") : "Flight"
        let date = flight.departure?.date.displayString ?? ""
        return "\(label) · \(date) · \(Format.duration(flight.durationMinutes))"
    }
}

private struct LegView: View {
    let leg: FlightLeg

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(leg.displayFlightNumber).font(.subheadline.bold())
                Text(Directory.airline(leg.airlineCode)?.name ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Format.duration(leg.durationMinutes))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            row(time: leg.departure, code: leg.departureAirport, name: leg.departureAirportName)
            row(time: leg.arrival, code: leg.arrivalAirport, name: leg.arrivalAirportName)
            let details = [leg.aircraft, leg.legroom].compactMap { $0 }
            if !details.isEmpty {
                Text(details.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private func row(time: LocalDateTime, code: String, name: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(time.timeString).font(.headline).frame(width: 84, alignment: .leading)
            Text(code).font(.headline)
            Text(name ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct LayoverView: View {
    let layover: Layover

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
            Text("\(Format.duration(layover.durationMinutes)) layover · \(layover.city ?? layover.airport)")
            if layover.overnight { Text("· overnight").foregroundStyle(.orange) }
            if layover.changeOfAirport { Text("· change airports").foregroundStyle(.orange) }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
