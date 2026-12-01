import FlightKit
import SwiftUI

/// "Trip Tip": a friendly line or two about the flight times, written by the
/// on-device model from facts the app works out. Without Apple Intelligence it
/// shows those facts plainly.
struct TripTipCard: View {
    let flights: [Flight]
    let cabin: CabinClass

    @State private var tip: String?
    private static var cache: [String: String] = [:]

    private var key: String { flights.map(\.id).joined(separator: "|") }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lightbulb.max.fill")
                .font(.system(size: 15))
                .foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28)
                .background(Theme.accent.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text("Trip Tip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                if let tip {
                    Text(tip)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                } else {
                    RoundedRectangle(cornerRadius: 4).fill(Theme.raised).frame(height: 12)
                    RoundedRectangle(cornerRadius: 4).fill(Theme.raised).frame(width: 180, height: 12)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.cardPadding)
        .card()
        .animation(Theme.spring, value: tip)
        .task(id: key) { await load() }
    }

    private func load() async {
        if let cached = Self.cache[key] { tip = cached; return }
        let facts = Self.facts(flights, cabin: cabin)
        let text = await AskAI.tripTip(facts: facts) ?? Self.plain(flights)
        Self.cache[key] = text
        tip = text
    }

    /// Everything the model may use, and nothing else.
    static func facts(_ flights: [Flight], cabin: CabinClass) -> String {
        var lines: [String] = []
        if let out = flights.first {
            lines.append("Outbound: leaves \(out.origin ?? "") \(out.departure?.date.displayString ?? "") at \(out.departure?.timeString ?? ""), lands \(out.destination ?? "") at \(out.arrival?.timeString ?? "") local time\(out.arrivalDayOffset > 0 ? " (\(out.arrivalDayOffset) day\(out.arrivalDayOffset == 1 ? "" : "s") later)" : ""). Flight time \(Format.duration(out.durationMinutes)).")
            if let city = Directory.airport(out.destination ?? "")?.city { lines.append("Destination city: \(city).") }
        }
        if flights.count > 1, let back = flights.last {
            lines.append("Return: leaves \(back.departure?.date.displayString ?? "") at \(back.departure?.timeString ?? ""), lands at \(back.arrival?.timeString ?? "") local time.")
        }
        for row in TripFacts(flights: flights, cabin: cabin).rows {
            lines.append("\(row.0): \(row.1).")
        }
        return lines.joined(separator: "\n")
    }

    /// The same facts as one plain sentence, for phones without Apple Intelligence.
    static func plain(_ flights: [Flight]) -> String {
        guard let out = flights.first else { return "" }
        var s = "You land at \(out.arrival?.timeString ?? "") local time"
        if out.arrivalDayOffset > 0 { s += ", \(out.arrivalDayOffset == 1 ? "the next day" : "\(out.arrivalDayOffset) days later")" }
        if let tight = flights.flatMap({ LayoverVerdict.check($0) }).first(where: { $0.level == .tight }) {
            s += ". Your connection in \(tight.airport) is tight (\(Format.duration(tight.minutes)))"
        }
        return s + "."
    }
}
