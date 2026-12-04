import SwiftUI

/// Your saved trips and recent searches as Flighty-size rows, like the
/// flight results: airline tile · flight number and price · "San Francisco
/// to Vancouver" · times (a saved trip) or what was searched (a recent one).
struct RecentSavedList: View {
    struct Row: Identifiable {
        let id: String
        /// Main airline for the chip; nil for a recent search.
        let airline: String?
        let origin: String
        let destination: String
        let dates: String
        /// "F8 1312" for a saved trip; nil for a recent search.
        var flightNumber: String? = nil
        /// The outbound's departure and arrival, for a saved trip.
        var departure: String? = nil
        var arrival: String? = nil
        var dayOffset = 0
        /// "Round trip · 1 traveler" for a recent search.
        var detail: String = ""
        let fare: String
        let status: String
        let statusColor: Color
        let open: () -> Void
        /// Recent searches can be removed; saved trips are removed from Saved.
        let remove: (() -> Void)?
        /// A saved trip's last flight id: its trip screen zooms out of this row.
        var zoomID: String? = nil
    }

    let rows: [Row]

    var body: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                Text("Your searches and saved trips show up here")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, minHeight: 64)
            }

            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, BigRowMetrics.dividerInset)
                }
                Button(action: row.open) { line(row) }
                    .buttonStyle(PressableStyle(scale: 0.99))
                    .modifier(OptionalZoomSource(id: row.zoomID))
                    .contextMenu {
                        if let remove = row.remove {
                            Button("Remove", systemImage: "trash", role: .destructive, action: remove)
                        }
                    }
            }
        }
        .animation(Theme.spring, value: rows.map(\.id))
    }

    private func line(_ row: Row) -> some View {
        BigRow(topLeading: row.flightNumber ?? (row.status == "Past" ? "Past search" : "Recent search"),
               from: BigRowMetrics.city(row.origin),
               to: BigRowMetrics.city(row.destination)) {
            if let airline = row.airline {
                RowAirlineTile(codes: [airline])
            } else {
                SymbolTile(systemName: "clock.arrow.circlepath")
            }
        } topTrailing: {
            if row.fare.isEmpty {
                Text(row.dates)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            } else {
                HStack(spacing: 6) {
                    Text(row.fare)
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    if row.status != "Saved" {
                        Text(row.status)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(row.statusColor)
                    }
                }
                .lineLimit(1)
            }
        } bottom: {
            if let departure = row.departure, let arrival = row.arrival {
                DepartArriveLine(origin: row.origin, departure: departure,
                                 destination: row.destination, arrival: arrival,
                                 dayOffset: row.dayOffset)
            } else {
                Text(row.detail.isEmpty ? row.dates : row.detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Marks a row as a zoom source only when it opens a trip screen.
private struct OptionalZoomSource: ViewModifier {
    let id: String?

    func body(content: Content) -> some View {
        if let id { content.zoomSource(id: id) } else { content }
    }
}
