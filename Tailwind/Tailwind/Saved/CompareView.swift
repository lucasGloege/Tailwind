import FlightKit
import SwiftUI

/// 2–3 saved trips side by side; the best value in each row is highlighted.
struct CompareView: View {
    let trips: [SavedTrip]

    private struct Row: Identifiable {
        var id: String { label }
        let label: String
        let values: [String]
        /// Index of the best column, if the row has a "best".
        let best: Int?
    }

    private func bestIndex(_ numbers: [Double?], lowerIsBetter: Bool = true) -> Int? {
        let present = numbers.enumerated().compactMap { i, v in v.map { (i, $0) } }
        guard present.count >= 2 else { return nil }
        let target = lowerIsBetter ? present.map(\.1).min()! : present.map(\.1).max()!
        let winners = present.filter { $0.1 == target }
        return winners.count == 1 ? winners[0].0 : nil
    }

    private var rows: [Row] {
        var rows: [Row] = []
        let prices = trips.map(\.currentPrice)
        rows.append(Row(label: "Price", values: trips.map { Format.price($0.currentPrice, currency: $0.currency) },
                        best: bestIndex(prices)))
        rows.append(Row(label: "Airline", values: trips.map { trip in trip.flights.first.map { Format.airlines($0) } ?? "—" }, best: nil))

        let legCount = trips.map(\.flights.count).max() ?? 1
        for leg in 0..<legCount {
            let name = legCount > 1 ? (leg == 0 ? "Outbound" : "Return") : "Flight"
            let flights = trips.map { leg < $0.flights.count ? $0.flights[leg] : nil }
            rows.append(Row(label: "\(name) date", values: flights.map { $0?.departure?.date.displayString ?? "—" }, best: nil))
            rows.append(Row(label: "\(name) times", values: flights.map { f in
                guard let f, let d = f.departure, let a = f.arrival else { return "—" }
                return "\(d.timeString) – \(a.timeString)\(f.arrivalDayOffset > 0 ? " +\(f.arrivalDayOffset)" : "")"
            }, best: nil))
            rows.append(Row(label: "\(name) duration", values: flights.map { $0.map { Format.duration($0.durationMinutes) } ?? "—" },
                            best: bestIndex(flights.map { $0.map { Double($0.durationMinutes) } })))
            rows.append(Row(label: "\(name) stops", values: flights.map { f in
                guard let f else { return "—" }
                return f.stops == 0 ? "Nonstop" : "\(f.stops) · \(f.layovers.map(\.airport).joined(separator: ", "))"
            }, best: bestIndex(flights.map { $0.map { Double($0.stops) } })))
            rows.append(Row(label: "\(name) aircraft", values: flights.map { f in
                guard let f else { return "—" }
                let a = f.legs.compactMap(\.aircraft)
                return a.isEmpty ? "—" : a.joined(separator: ", ")
            }, best: nil))
        }
        return rows
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
                GridRow {
                    Color.clear.frame(width: 90, height: 1)
                    ForEach(trips) { trip in
                        SavedTripTile(trip: trip)
                            .frame(width: 180)
                    }
                }
                .padding(.bottom, 12)

                ForEach(rows) { row in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow(alignment: .top) {
                        Text(row.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 90, alignment: .leading)
                        ForEach(Array(row.values.enumerated()), id: \.offset) { i, value in
                            Text(value)
                                .font(.subheadline.weight(row.best == i ? .bold : .regular))
                                .foregroundStyle(row.best == i ? Theme.priceDown : Color.primary)
                                .frame(width: 180, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding()
        }
        .scrollIndicators(.hidden)
        .screenBackground()
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
    }
}
