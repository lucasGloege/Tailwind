import FlightKit
import SwiftUI

/// What one day in the cheaper-days row knows so far.
enum DayFare: Equatable {
    case loading
    case price(Double)
    /// Searched, but nothing matched (or it didn't load).
    case empty

    var price: Double? {
        if case let .price(p) = self { return p }
        return nil
    }
}

/// The days either side of the search date with their cheapest fares.
/// Tap a day to search it instead.
struct NearbyDaysStrip: View {
    /// Departure dates, in order; includes `selected`.
    let days: [LocalDate]
    let selected: LocalDate
    let fares: [LocalDate: DayFare]
    let currency: String
    let onPick: (LocalDate) -> Void

    private var selectedPrice: Double? { fares[selected]?.price }

    /// Cheapest among the days shown.
    private var cheapest: Double? { days.compactMap { fares[$0]?.price }.min() }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Nearby days").font(.footnote.weight(.medium))
                Spacer()
                if let note = savingsNote {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Theme.priceDown)
                        .transition(.opacity)
                }
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.self) { day in
                    DayCell(day: day, fare: fares[day] ?? .loading,
                            isSelected: day == selected,
                            isCheapest: cheapest != nil && fares[day]?.price == cheapest,
                            isCheaper: isCheaper(day),
                            currency: currency) {
                        onPick(day)
                    }
                    .disabled(day == selected)
                }
            }
        }
        .padding(12)
        .card(radius: 12)
        .animation(Theme.spring, value: fares)
    }

    private func isCheaper(_ day: LocalDate) -> Bool {
        guard let base = selectedPrice, let p = fares[day]?.price else { return false }
        return p < base
    }

    /// "Save $40 on Thu" when a nearby day beats the one you picked.
    private var savingsNote: String? {
        guard let base = selectedPrice, let low = cheapest, low < base,
              let day = days.first(where: { fares[$0]?.price == low }) else { return nil }
        return "Save \(Format.price(base - low, currency: currency)) on \(Self.weekday(day))"
    }

    static func weekday(_ day: LocalDate) -> String {
        day.utcStart.formatted(Date.FormatStyle(timeZone: TimeZone(identifier: "UTC")!).weekday(.abbreviated))
    }

    static func dayNumber(_ day: LocalDate) -> String { "\(day.day)" }
}

private struct DayCell: View {
    let day: LocalDate
    let fare: DayFare
    let isSelected: Bool
    let isCheapest: Bool
    let isCheaper: Bool
    let currency: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(NearbyDaysStrip.weekday(day))
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                Text(NearbyDaysStrip.dayNumber(day))
                    .font(.subheadline.weight(.semibold))
                Group {
                    switch fare {
                    case .loading:
                        Capsule().fill(Theme.raised).frame(width: 28, height: 8)
                            .frame(height: 14)
                    case let .price(p):
                        Text(Format.price(p, currency: currency))
                            .foregroundStyle(isCheaper ? Theme.priceDown : Theme.secondary)
                    case .empty:
                        Text("—").foregroundStyle(Theme.tertiary)
                    }
                }
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(isSelected ? Theme.accentSoft : Theme.raised.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Theme.accent : (isCheapest ? Theme.priceDown.opacity(0.6) : .clear),
                              lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .accessibilityLabel(accessibility)
    }

    private var accessibility: String {
        let date = day.displayString
        switch fare {
        case .loading: return "\(date), checking"
        case let .price(p): return "\(date), \(Format.price(p, currency: currency))\(isSelected ? ", selected" : "")"
        case .empty: return "\(date), no flights"
        }
    }
}
