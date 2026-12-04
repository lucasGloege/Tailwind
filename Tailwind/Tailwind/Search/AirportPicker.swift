import FlightKit
import MapKit
import SwiftUI

/// Pick an airport, every airport in a city or country, your home airports
/// together, or a place with no airport (Lake Tahoe → Reno).
struct AirportPicker: View {
    let title: String
    /// Offered at the top before you type ("Home · SFO + SJC").
    var home: AirportChoice? = nil
    let onPick: (AirportChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var places = PlaceCompleter()
    /// A place being looked up after it was tapped.
    @State private var resolving: String?
    @State private var noAirport: String?

    /// Worked out once per keystroke (in `search`), not on every render:
    /// each pass scans every airport and country, and the map
    /// suggestions arriving re-render the list several times per letter.
    @State private var results: [Airport] = []
    @State private var areas: [AirportChoice] = []

    private func search(_ text: String) {
        results = Directory.searchAirports(text, limit: 40)
        // Whole cities and countries: the metro list first, then cities with
        // several airports and countries found by name.
        let metros = Directory.searchMetros(text).compactMap(AirportChoice.metro)
        let found = (PlaceResolver.cities(matching: text) + PlaceResolver.countries(matching: text))
            .compactMap { AirportChoice.place($0) }
        var seen = Set<Set<String>>()
        areas = (metros + found).filter { seen.insert(Set($0.codes)).inserted }
    }

    /// Map suggestions that aren't just an airport city already listed.
    private var suggestions: [MKLocalSearchCompletion] {
        let cities = Set(results.compactMap { $0.city?.lowercased() })
        return places.results
            .filter { !cities.contains($0.title.lowercased()) }
            .prefix(4)
            .map { $0 }
    }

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
                        ForEach(areas, id: \.self) { areaRow($0, label: $0.areaName ?? $0.title, icon: "building.2.fill") }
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
                                    returnMark(.airport(airport.code))
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                if !suggestions.isEmpty {
                    Section {
                        ForEach(suggestions, id: \.self) { completion in
                            Button { resolve(completion) } label: {
                                HStack(spacing: 12) {
                                    Group {
                                        if resolving == completion.title {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "mappin.circle.fill")
                                                .foregroundStyle(Theme.secondary)
                                        }
                                    }
                                    .frame(width: 48, alignment: .leading)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(completion.title)
                                        if !completion.subtitle.isEmpty {
                                            Text(completion.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    returnMark(.place(completion))
                                }
                                .foregroundStyle(.primary)
                            }
                            .disabled(resolving != nil)
                        }
                    } header: {
                        Text("Places")
                    } footer: {
                        Text("For a place without an airport, Tailwind flies you to the nearest one.")
                    }
                }
            }
            .overlay {
                if text.isEmpty && home == nil {
                    ContentUnavailableView("Search airports", systemImage: "airplane.departure",
                                           description: Text("Type a city, a country, an airport, or any place."))
                } else if !text.isEmpty && results.isEmpty && areas.isEmpty && suggestions.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "City, country, airport or place")
            .onChange(of: text) {
                search(text)
                places.query = text
            }
            // Return picks the top row ("Raleigh" ↩ → RDU), like Apple Maps;
            // that row shows a small return mark so you know what you'll get.
            .onSubmit(of: .search) { pickTop() }
            .alert("No airport nearby", isPresented: Binding(get: { noAirport != nil }, set: { if !$0 { noAirport = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("There's no airport with flights near \(noAirport ?? "there"). Try a nearby city.")
            }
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
                returnMark(.area(choice))
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("\(label), \(choice.codes.joined(separator: ", "))")
    }

    /// A map place: find where it is, then the airports people fly into.
    private func resolve(_ completion: MKLocalSearchCompletion) {
        resolving = completion.title
        Task {
            defer { resolving = nil }
            let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
            guard let item = try? await search.start().mapItems.first,
                  let place = PlaceResolver.near(item.location.coordinate, name: completion.title) else {
                noAirport = completion.title
                return
            }
            // The town is an airport city after all ("Austin"): no "nearest" line.
            let near = place.note == nil ? nil : completion.title
            if let choice = AirportChoice.place(place, nearTo: near) {
                pick(choice)
            }
        }
    }

    /// What return picks: the first row of the list, top to bottom.
    private enum Top: Equatable {
        case area(AirportChoice), airport(String), place(MKLocalSearchCompletion)
    }

    private var top: Top? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        if let first = areas.first { return .area(first) }
        if let first = results.first { return .airport(first.code) }
        if let first = suggestions.first { return .place(first) }
        return nil
    }

    private func pickTop() {
        guard resolving == nil else { return }
        switch top {
        case .area(let choice): pick(choice)
        case .airport(let code):
            if let airport = results.first(where: { $0.code == code }) { pick(AirportChoice(airport)) }
        case .place(let completion): resolve(completion)
        case nil: break
        }
    }

    /// The small return mark on the row return would pick.
    @ViewBuilder
    private func returnMark(_ row: Top) -> some View {
        if top == row {
            Spacer(minLength: 8)
            Image(systemName: "return")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.tertiary)
                .accessibilityHidden(true)
        }
    }

    private func pick(_ choice: AirportChoice) {
        onPick(choice)
        dismiss()
    }
}

/// Apple Maps' suggestions as you type: towns, parks, landmarks.
@Observable
final class PlaceCompleter: NSObject, @preconcurrency MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    var query = "" {
        didSet {
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            if trimmed.count < 3 {
                results = []
            } else {
                completer.queryFragment = trimmed
            }
        }
    }

    override init() {
        super.init()
        completer.resultTypes = [.address, .pointOfInterest]
        completer.delegate = self
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = completer.results
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        results = []
    }
}
