import FlightKit
import SwiftUI

/// Who's flying and in which cabin.
struct TravelersSheet: View {
    @Binding var passengers: Passengers
    @Binding var cabin: CabinClass
    @Environment(\.dismiss) private var dismiss

    private let maxTravelers = 9

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    stepper("Adults", detail: "12+", value: $passengers.adults, range: 1...maxTravelers)
                    stepper("Children", detail: "2–11", value: $passengers.children, range: 0...8)
                    stepper("Infants in seat", detail: "Under 2", value: $passengers.infantsInSeat, range: 0...4)
                    stepper("Infants on lap", detail: "Under 2", value: $passengers.infantsOnLap,
                            range: 0...max(0, passengers.adults))
                } header: {
                    Text("Travelers")
                } footer: {
                    if passengers.children + passengers.infantsOnLap + passengers.infantsInSeat > 0 {
                        Text("Google shows fewer flights for trips with children or infants, especially in premium cabins. Prices are for everyone.")
                    } else {
                        Text("Prices are totals for everyone, with the price per person underneath.")
                    }
                }

                Section("Cabin") {
                    Picker("Cabin", selection: $cabin) {
                        ForEach(CabinClass.allCases, id: \.self) { c in
                            Text(c.title).tag(c)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
            .navigationTitle("Who's flying")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .tint(Theme.accent)
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.selection, trigger: passengers)
        .sensoryFeedback(.selection, trigger: cabin)
    }

    private func stepper(_ title: String, detail: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: Binding(
            get: { value.wrappedValue },
            set: { new in
                let others = passengers.total - value.wrappedValue
                value.wrappedValue = min(new, maxTravelers - others)
                passengers.infantsOnLap = min(passengers.infantsOnLap, passengers.adults)
            }
        ), in: range) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text("\(value.wrappedValue)")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }
}
