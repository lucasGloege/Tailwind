import FlightKit
import SwiftUI

/// Pick one or more home airports. The first one pre-fills "From".
struct HomeAirportsPicker: View {
    @Environment(UserPrefs.self) private var prefs
    @State private var text = ""

    private var results: [Airport] { Directory.searchAirports(text, limit: 30) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !prefs.settings.homeAirports.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(prefs.settings.homeAirports, id: \.self) { code in
                            Button {
                                withAnimation(.snappy) { prefs.toggleHomeAirport(code) }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(code).font(.subheadline.weight(.semibold))
                                    Image(systemName: "xmark").font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary)
                                }
                                .pill(height: 34)
                                .foregroundStyle(.primary)
                                .background(Theme.raised, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove \(code)")
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
            }

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("City, airport or code", text: $text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(12)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            List(results) { airport in
                let selected = prefs.settings.homeAirports.contains(airport.code)
                Button {
                    withAnimation(.snappy) { prefs.toggleHomeAirport(airport.code) }
                } label: {
                    HStack(spacing: 12) {
                        Text(airport.code).font(.headline.monospaced()).frame(width: 48, alignment: .leading)
                        VStack(alignment: .leading) {
                            Text(airport.city ?? airport.name).font(.subheadline.weight(.medium))
                            Text(airport.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    }
                    .foregroundStyle(.primary)
                }
            }
            .listStyle(.plain)
            .overlay {
                if text.isEmpty {
                    ContentUnavailableView("Find your airports", systemImage: "house",
                                           description: Text("Add the airports you usually fly from."))
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }
}
