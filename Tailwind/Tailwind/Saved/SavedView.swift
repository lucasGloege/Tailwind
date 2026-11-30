import FlightKit
import SwiftUI

struct SavedView: View {
    @Environment(LibraryStore.self) private var library
    @Binding var path: [Route]

    @State private var selecting = false
    @State private var selection: [UUID] = []
    @State private var showPast = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            if library.trips.isEmpty {
                ContentUnavailableView(
                    "No saved trips",
                    systemImage: "star",
                    description: Text("Tap the star on a trip to save it here and keep an eye on the price.")
                )
                .padding(.top, 80)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    if library.upcoming.isEmpty {
                        Text("No upcoming trips")
                            .foregroundStyle(.secondary)
                    } else {
                        grid(library.upcoming)
                        Text(lastCheckedText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }

                    if !library.past.isEmpty {
                        Button {
                            withAnimation(Theme.spring) { showPast.toggle() }
                        } label: {
                            HStack {
                                Text("Past").font(.title3.weight(.semibold))
                                Text("\(library.past.count)").foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(showPast ? 0 : -90))
                            }
                            .foregroundStyle(.primary)
                        }
                        if showPast { grid(library.past) }
                    }
                }
                .padding()
            }
        }
        .scrollIndicators(.hidden)
        .screenBackground()
        .refreshable { await library.refreshPrices() }
        .animation(Theme.spring, value: library.trips)
        .navigationTitle("Saved")
        .toolbar {
            if library.upcoming.count + library.past.count >= 2 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Cancel" : "Compare") {
                        withAnimation(Theme.spring) {
                            selecting.toggle()
                            selection = []
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                Button {
                    let trips = selection.compactMap { id in library.trips.first { $0.id == id } }
                    path.append(.compare(trips))
                } label: {
                    Text(selection.count < 2 ? "Pick 2 or 3 trips" : "Compare \(selection.count) trips")
                        .contentTransition(.numericText())
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selection.count < 2)
                .padding()
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private func grid(_ trips: [SavedTrip]) -> some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(trips) { trip in
                Button {
                    tap(trip)
                } label: {
                    SavedTripTile(trip: trip, selecting: selecting, selected: selection.contains(trip.id))
                }
                .buttonStyle(PressableStyle())
                .zoomSource(id: trip.flights.last?.id ?? trip.id.uuidString)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
                .contextMenu {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        withAnimation { library.remove(trip.id) }
                    }
                }
            }
        }
    }

    private func tap(_ trip: SavedTrip) {
        guard selecting else {
            path.append(.summary(trip.query, trip.flights))
            return
        }
        withAnimation(Theme.snappy) {
            if let i = selection.firstIndex(of: trip.id) {
                selection.remove(at: i)
            } else if selection.count < 3 {
                selection.append(trip.id)
            }
        }
    }

    private var lastCheckedText: String {
        if library.isRefreshing { return "Checking prices…" }
        let dates = library.upcoming.compactMap(\.lastChecked)
        guard let oldest = dates.min(), dates.count == library.upcoming.count else {
            return "Pull down to check current prices"
        }
        return "Prices checked \(oldest.formatted(.relative(presentation: .named))) · pull to refresh"
    }
}
