import FlightKit
import SwiftUI

struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @State private var picking: AirportField?
    @Environment(LibraryStore.self) private var library

    enum AirportField: String, Identifiable {
        case origin, destination
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                Picker("Trip", selection: $model.isRoundTrip) {
                    Text("Round trip").tag(true)
                    Text("One way").tag(false)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                airportButton(label: "From", airport: model.origin) { picking = .origin }
                airportButton(label: "To", airport: model.destination) { picking = .destination }
            } footer: {
                HStack {
                    Spacer()
                    Button("Swap", systemImage: "arrow.up.arrow.down") { model.swap() }
                        .font(.footnote)
                }
            }

            Section {
                DatePicker("Depart", selection: $model.departDate, in: Date.now..., displayedComponents: .date)
                if model.isRoundTrip {
                    DatePicker("Return", selection: $model.returnDate, in: model.departDate..., displayedComponents: .date)
                }
            }

            Section {
                NavigationLink {
                    TimeWindowEditor(title: model.isRoundTrip ? "Outbound times" : "Flight times",
                                     window: $model.outboundWindow)
                } label: {
                    LabeledContent(model.isRoundTrip ? "Outbound" : "Times",
                                   value: TimeWindowText.summary(model.outboundWindow))
                }
                if model.isRoundTrip {
                    NavigationLink {
                        TimeWindowEditor(title: "Return times", window: $model.returnWindow)
                    } label: {
                        LabeledContent("Return", value: TimeWindowText.summary(model.returnWindow))
                    }
                }
                Toggle("Check nearby airports", isOn: $model.includeNearby)
            } header: {
                Text("Options")
            }

            Section {
                Button {
                    runSearch()
                } label: {
                    Text("Search flights")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canSearch)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if !library.recents.isEmpty {
                Section {
                    ForEach(library.recents) { recent in
                        Button { apply(recent) } label: { recentRow(recent) }
                    }
                    .onDelete { library.removeRecents(at: $0) }
                } header: {
                    HStack {
                        Text("Recent searches")
                        Spacer()
                        Button("Clear") { withAnimation { library.clearRecents() } }
                            .font(.caption)
                            .textCase(nil)
                    }
                }
            }
        }
        .navigationTitle("Tailwind")

        .onChange(of: model.departDate) { model.departDateChanged() }
        .sheet(item: $picking) { field in
            AirportPicker(title: field == .origin ? "Flying from" : "Flying to") { airport in
                if field == .origin { model.origin = airport } else { model.destination = airport }
            }
        }
    }

    private func runSearch() {
        guard let query = model.query else { return }
        library.addRecent(RecentSearch(
            origin: query.origins.first ?? "",
            destination: query.destinations.first ?? "",
            departure: query.departureDate,
            returnDate: query.returnDate
        ))
        path.append(.outbound(query, includeNearby: model.includeNearby))
    }

    /// Fill the form from a recent search. Dates in the past are left as they are.
    private func apply(_ recent: RecentSearch) {
        withAnimation(.snappy) {
            model.origin = Directory.airport(recent.origin)
            model.destination = Directory.airport(recent.destination)
            model.isRoundTrip = recent.returnDate != nil
            let today = LocalDate(Date())
            if recent.departure >= today {
                model.departDate = recent.departure.localNoon
                if let r = recent.returnDate { model.returnDate = r.localNoon }
            }
        }
    }

    private func recentRow(_ recent: RecentSearch) -> some View {
        HStack {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary)
            Text("\(recent.origin) → \(recent.destination)")
                .font(.headline)
                .foregroundStyle(.primary)
            Spacer()
            Text(recentDates(recent))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func recentDates(_ r: RecentSearch) -> String {
        if let ret = r.returnDate { return "\(r.departure.displayString) – \(ret.displayString)" }
        return r.departure.displayString
    }

    private func airportButton(label: String, airport: Airport?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                if let airport {
                    Text(airport.code).font(.title3.bold()).foregroundStyle(.primary)
                    Text(airport.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                } else {
                    Text("Choose airport").foregroundStyle(.tint)
                }
                Spacer()
            }
        }
    }
}
