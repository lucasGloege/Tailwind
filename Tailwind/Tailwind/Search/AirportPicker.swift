import FlightKit
import SwiftUI

struct AirportPicker: View {
    let title: String
    let onPick: (Airport) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var results: [Airport] { Directory.searchAirports(text, limit: 40) }

    var body: some View {
        NavigationStack {
            List(results) { airport in
                Button {
                    onPick(airport)
                    dismiss()
                } label: {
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
            .overlay {
                if text.isEmpty {
                    ContentUnavailableView("Search airports", systemImage: "airplane.departure",
                                           description: Text("Type a city, airport name or code."))
                } else if results.isEmpty {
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
}
