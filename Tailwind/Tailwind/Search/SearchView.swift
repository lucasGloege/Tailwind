import FlightKit
import SwiftUI

struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @State private var picking: AirportField?
    @State private var showSettings = false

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
                    if let query = model.query { path.append(.outbound(query, includeNearby: model.includeNearby)) }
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
        }
        .navigationTitle("Tailwind")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: model.departDate) { model.departDateChanged() }
        .sheet(item: $picking) { field in
            AirportPicker(title: field == .origin ? "Flying from" : "Flying to") { airport in
                if field == .origin { model.origin = airport } else { model.destination = airport }
            }
        }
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
