import FlightKit
import SwiftUI

/// "I'll pay up to ___ more for my airlines" — dollar amount or percentage.
struct ToleranceEditor: View {
    @Environment(UserPrefs.self) private var prefs

    private enum Mode: String, CaseIterable, Identifiable {
        case amount = "Dollars", percent = "Percent"
        var id: String { rawValue }
    }

    private var mode: Binding<Mode> {
        Binding(
            get: {
                if case .percent = prefs.settings.tolerance { return .percent }
                return .amount
            },
            set: { newMode in
                withAnimation(.snappy) {
                    prefs.settings.tolerance = newMode == .amount ? .amount(50) : .percent(15)
                }
            }
        )
    }

    private var value: Binding<Double> {
        Binding(
            get: {
                switch prefs.settings.tolerance {
                case let .amount(v), let .percent(v): return v
                }
            },
            set: { v in
                switch prefs.settings.tolerance {
                case .amount: prefs.settings.tolerance = .amount(v)
                case .percent: prefs.settings.tolerance = .percent(v)
                }
            }
        )
    }

    private var isPercent: Bool { mode.wrappedValue == .percent }

    private var headline: String {
        let v = Int(value.wrappedValue)
        if v == 0 { return "Only if it's the cheapest" }
        return isPercent ? "Up to \(v)% more" : "Up to $\(v) more"
    }

    var body: some View {
        VStack(spacing: 28) {
            Picker("Type", selection: mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Text(headline)
                .font(.system(size: 34, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: value.wrappedValue)
                .multilineTextAlignment(.center)

            Slider(value: value, in: isPercent ? 0...50 : 0...200, step: isPercent ? 1 : 5)
                .sensoryFeedback(.selection, trigger: value.wrappedValue)

            Text(example)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }

    private var example: String {
        let ceiling = prefs.settings.tolerance.ceiling(over: 300)
        let names = prefs.settings.favoriteAirlines.prefix(2).map { AirlineBrand.name(for: $0) }
        let who = names.isEmpty ? "your airlines" : names.joined(separator: " or ")
        return "If the cheapest flight is $300, flights on \(who) up to $\(Int(ceiling.rounded())) will show first."
    }
}
