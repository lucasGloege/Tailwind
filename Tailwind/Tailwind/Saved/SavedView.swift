import FlightKit
import SwiftUI

struct SavedView: View {
    @Environment(LibraryStore.self) private var library
    @Binding var path: [Route]

    @State private var selecting = false
    @State private var selection: [UUID] = []

    private let columns = Theme.tileColumns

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
                VStack(alignment: .leading, spacing: 12) {
                    summary
                    if library.upcoming.isEmpty {
                        Text("No upcoming trips")
                            .foregroundStyle(Theme.secondary)
                    } else {
                        grid(library.upcoming)
                        Text(lastCheckedText)
                            .font(.caption)
                            .foregroundStyle(Theme.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }

                    if !library.past.isEmpty {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Past").font(.headline)
                            Spacer()
                            Text("\(library.past.count) trip\(library.past.count == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(Theme.secondary)
                        }
                        .padding(.top, 12)
                        pastList
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 24)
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
                        .shimmer(recentlyDropped(trip))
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

    private var summary: some View {
        let cheaper = library.upcoming.filter { ($0.priceChange ?? 0) < 0 }.count
        return VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 16) {
            Text("\(Text("\(library.upcoming.count)").foregroundStyle(.primary).fontWeight(.medium)) upcoming")
            if cheaper > 0 {
                Text("\(Text("\(cheaper)").foregroundStyle(Theme.priceDown).fontWeight(.medium)) cheaper since saved")
            }
            Spacer()
          }
          .font(.footnote)
          .foregroundStyle(Theme.secondary)
          if library.isRefreshing {
              TakeoffIndicator().transition(.opacity)
          }
        }
        .animation(Theme.spring, value: library.isRefreshing)
    }

    private func recentlyDropped(_ trip: SavedTrip) -> Bool {
        guard let change = trip.priceChange, change < 0, let checked = trip.lastChecked else { return false }
        return Date().timeIntervalSince(checked) < 24 * 3600
    }

    /// Past trips as quiet rows: airline color, route, dates, what you paid.
    private var pastList: some View {
        VStack(spacing: 0) {
            ForEach(Array(library.past.enumerated()), id: \.element.id) { index, trip in
                if index > 0 {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 28)
                }
                Button { tap(trip) } label: {
                    HStack(spacing: 12) {
                        Capsule()
                            .fill(Livery.accent(for: trip.mainAirline ?? ""))
                            .frame(width: 4, height: 20)
                        Text("\(trip.origin) → \(trip.destination)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(pastDates(trip))
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                        Text(Format.price(trip.currentPrice, currency: trip.currency))
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(Theme.secondary)
                            .frame(minWidth: 52, alignment: .trailing)
                        if selecting {
                            Image(systemName: selection.contains(trip.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selection.contains(trip.id) ? Theme.accent : Theme.tertiary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.99))
                .contextMenu {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        withAnimation { library.remove(trip.id) }
                    }
                }
            }
        }
        .card(radius: 14)
    }

    private func pastDates(_ trip: SavedTrip) -> String {
        let dep = trip.departureDate?.shortString ?? ""
        if let ret = trip.returnDate { return "\(dep) – \(ret.shortString)" }
        return dep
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
