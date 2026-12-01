import FlightKit
import SwiftUI

/// Pick an airport, every airport in a city ("Chicago · ORD + MDW"), or your
/// home airports together.
struct AirportPicker: View {
    let title: String
    /// Offered at the top before you type ("Home · SFO + SJC").
    var home: AirportChoice? = nil
    let onPick: (AirportChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var results: [Airport] { Directory.searchAirports(text, limit: 40) }
    private var areas: [AirportChoice] { Directory.searchMetros(text).compactMap(AirportChoice.metro) }

    var body: some View {
        NavigationStack {
            List {
                if text.isEmpty, let home {
                    Section {
                        areaRow(home, label: "Home airports", icon: "house.fill")
                    }
                }
                if !areas.isEmpty {
                    Section("All airports") {
                        ForEach(areas, id: \.self) { areaRow($0, label: $0.areaName ?? "", icon: "building.2.fill") }
                    }
                }
                if !results.isEmpty {
                    Section(areas.isEmpty ? "" : "One airport") {
                        ForEach(results) { airport in
                            Button { pick(AirportChoice(airport)) } label: {
                                HStack(spacing: 12) {
                                    Text(airport.code)
                                        .font(.headline.monospaced())
                                        .frame(width: 48, alignment: .leading)
                                    Text(airport.name)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .overlay {
                if text.isEmpty && home == nil {
                    ContentUnavailableView("Search airports", systemImage: "airplane.departure",
                                           description: Text("Type a city, airport name or code."))
                } else if !text.isEmpty && results.isEmpty && areas.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "City, airport or code")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func areaRow(_ choice: AirportChoice, label: String, icon: String) -> some View {
        Button { pick(choice) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 48, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                    Text(choice.codesText)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("\(label), \(choice.codes.joined(separator: ", "))")
    }

    private func pick(_ choice: AirportChoice) {
        onPick(choice)
        dismiss()
    }
}
