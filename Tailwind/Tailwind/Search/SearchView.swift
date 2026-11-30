import FlightKit
import SwiftUI

/// The search screen: a ticket you fill in, then recent searches and saved trips.
struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var hSize

    /// Two columns on wide screens (iPhone Duo open).
    private var isWide: Bool { hSize == .regular }

    @State private var picking: AirportField?
    @State private var editingDate: DateField?
    @State private var showOptions = false
    @State private var swapTurns = 0.0

    enum AirportField: String, Identifiable {
        case origin, destination
        var id: String { rawValue }
    }

    enum DateField: String, Identifiable {
        case depart, returning
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            if isWide {
                HStack(alignment: .top, spacing: Theme.columnGap) {
                    composer.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 24) {
                        if !library.recents.isEmpty { recents }
                        if !library.upcoming.isEmpty { savedTrips }
                        if library.recents.isEmpty && library.upcoming.isEmpty {
                            ContentUnavailableView("Your trips land here", systemImage: "airplane.departure",
                                                   description: Text("Recent searches and saved trips show up on this side"))
                                .padding(.top, 48)
                        }
                    }
                    .padding(.top, 64)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    composer
                    if !library.recents.isEmpty {
                        recents.padding(.top, 16)
                    }
                    if !library.upcoming.isEmpty {
                        savedTrips.padding(.top, library.recents.isEmpty ? 16 : 8)
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .screenBackground()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onChange(of: model.departDate) { model.departDateChanged() }
        .sheet(item: $picking) { field in
            AirportPicker(title: field == .origin ? "Flying from" : "Flying to") { airport in
                withAnimation(Theme.spring) {
                    if field == .origin { model.origin = airport } else { model.destination = airport }
                }
            }
        }
        .sheet(item: $editingDate) { field in
            DateSheet(
                title: field == .depart ? "Depart" : "Return",
                date: field == .depart ? $model.departDate : $model.returnDate,
                earliest: field == .depart ? Calendar.current.startOfDay(for: .now) : model.departDate
            )
        }
        .sheet(isPresented: $showOptions) {
            SearchOptionsSheet(model: model)
        }
    }

    /// Header, ticket, options and the Search button.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            ticket
            optionsRow
            Button("Search flights") { runSearch() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSearch)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Where to?")
                .font(.largeTitle.weight(.semibold))
            Spacer()
            Menu {
                Picker("Trip", selection: $model.isRoundTrip.animation(Theme.spring)) {
                    Text("Round trip").tag(true)
                    Text("One way").tag(false)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.isRoundTrip ? "Round trip" : "One way")
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Theme.raised, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
            }
            .sensoryFeedback(.selection, trigger: model.isRoundTrip)
        }
        .padding(.top, 8)
    }

    // MARK: Ticket

    private var ticket: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                endpoint(label: "From", airport: model.origin, alignment: .leading) { picking = .origin }

                ZStack {
                    FlightPath(stops: 0, tint: Theme.tertiary, showsPlane: true)
                    Button {
                        withAnimation(Theme.spring) {
                            model.swap()
                            swapTurns += 180
                        }
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(Theme.raised, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                            .rotationEffect(.degrees(swapTurns))
                    }
                    .buttonStyle(PressableStyle(scale: 0.94))
                    .accessibilityLabel("Swap airports")
                    .sensoryFeedback(.impact(weight: .light), trigger: swapTurns)
                }
                .padding(.top, 16)

                endpoint(label: "To", airport: model.destination, alignment: .trailing) { picking = .destination }
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.top, 16)
            .padding(.bottom, 12)

            TicketTear()

            HStack(spacing: 0) {
                dateCell(label: "Depart", date: model.departDate, alignment: .leading) { editingDate = .depart }
                if model.isRoundTrip {
                    dateCell(label: "Return", date: model.returnDate, alignment: .trailing) { editingDate = .returning }
                        .transition(.opacity.combined(with: .offset(x: 8)))
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .card(radius: Theme.Radius.tile)
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
    }

    private func endpoint(label: String, airport: Airport?, alignment: HorizontalAlignment,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: alignment, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                Text(airport?.code ?? "···")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(airport == nil ? Theme.tertiary : Color.primary)
                    .contentTransition(.numericText())
                Text(airport.map { $0.city ?? $0.name } ?? "Choose airport")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 104, alignment: alignment == .leading ? .leading : .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func dateCell(label: String, date: Date, alignment: HorizontalAlignment,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: alignment, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary)
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
    }

    // MARK: Options

    private var optionsSummary: String {
        let timesSet = !model.outboundWindow.isEmpty || (model.isRoundTrip && !model.returnWindow.isEmpty)
        let times = timesSet ? "Custom times" : "Any time"
        let nearby = model.includeNearby ? "Nearby airports on" : "Exact airports only"
        return "\(times) · \(nearby)"
    }

    private var optionsRow: some View {
        Button { showOptions = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                Text(optionsSummary)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .contentTransition(.opacity)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(.horizontal, Theme.cardPadding)
            .frame(height: Theme.rowHeight)
            .card()
        }
        .buttonStyle(PressableStyle(scale: 0.99))
    }

    // MARK: Recent

    private var recents: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Recent", trailing: AnyView(
                Button("Clear") { withAnimation(Theme.spring) { library.clearRecents() } }
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            ))
            if isWide {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) { recentItems }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) { recentItems }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    @ViewBuilder
    private var recentItems: some View {
        ForEach(Array(library.recents.prefix(8).enumerated()), id: \.element.id) { i, recent in
            Button { apply(recent) } label: { RecentStub(recent: recent, fillsWidth: isWide) }
                .buttonStyle(PressableStyle())
                .contextMenu {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        withAnimation(Theme.spring) { library.removeRecents(at: IndexSet(integer: i)) }
                    }
                }
        }
    }

    // MARK: Saved

    private var savedTrips: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Saved trips")
            if isWide {
                LazyVGrid(columns: Theme.tileColumns, spacing: 12) { savedItems }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) { savedItems }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }

    @ViewBuilder
    private var savedItems: some View {
        ForEach(library.upcoming.prefix(6)) { trip in
            Button { path.append(.summary(trip.query, trip.flights)) } label: {
                SavedTripTile(trip: trip).frame(width: isWide ? nil : 172)
            }
            .buttonStyle(PressableStyle())
            .zoomSource(id: trip.flights.last?.id ?? trip.id.uuidString)
        }
    }

    // MARK: Actions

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

    /// Fill the ticket from a recent search. Dates in the past are left as they are.
    private func apply(_ recent: RecentSearch) {
        withAnimation(Theme.spring) {
            model.origin = Directory.airport(recent.origin)
            model.destination = Directory.airport(recent.destination)
            model.isRoundTrip = recent.returnDate != nil
            if recent.departure >= LocalDate(Date()) {
                model.departDate = recent.departure.localNoon
                if let r = recent.returnDate { model.returnDate = r.localNoon }
            }
        }
    }
}

/// A small ticket stub for a recent search.
private struct RecentStub: View {
    let recent: RecentSearch
    var fillsWidth = false

    private var dates: String {
        if let ret = recent.returnDate { return "\(recent.departure.shortString) – \(ret.shortString)" }
        return "\(recent.departure.shortString) · One way"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(recent.origin)
                FlightPath(stops: 0, tint: Theme.tertiary)
                Text(recent.destination)
            }
            .font(.headline)
            Text(dates)
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(.primary)
        .padding(12)
        .frame(width: fillsWidth ? nil : 168, alignment: .leading)
        .frame(maxWidth: fillsWidth ? .infinity : nil, alignment: .leading)
        .card()
    }
}

/// Times and nearby airports in one sheet.
private struct SearchOptionsSheet: View {
    @Bindable var model: SearchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        TimeWindowEditor(title: model.isRoundTrip ? "Outbound times" : "Flight times",
                                         window: $model.outboundWindow)
                    } label: {
                        LabeledContent(model.isRoundTrip ? "Outbound" : "Flight",
                                       value: TimeWindowText.summary(model.outboundWindow))
                    }
                    if model.isRoundTrip {
                        NavigationLink {
                            TimeWindowEditor(title: "Return times", window: $model.returnWindow)
                        } label: {
                            LabeledContent("Return", value: TimeWindowText.summary(model.returnWindow))
                        }
                    }
                } header: {
                    Text("Times")
                }

                Section {
                    Toggle("Check nearby airports", isOn: $model.includeNearby)
                } footer: {
                    Text("Also looks at major airports within about 75 miles of either end")
                }
            }
            .navigationTitle("Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Graphical calendar in a half-height sheet.
private struct DateSheet: View {
    let title: String
    @Binding var date: Date
    let earliest: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DatePicker(title, selection: $date, in: earliest..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(.horizontal)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .onChange(of: date) { dismiss() }
        }
        .presentationDetents([.height(468)])
    }
}
