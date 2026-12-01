import FlightKit
import SwiftUI

/// The search screen: a ticket you fill in, then your saved trips and recent
/// searches.
struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @Environment(LibraryStore.self) private var library
    @Environment(UserPrefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.mapStage) private var stage

    /// Two columns on wide screens (iPhone Duo open).
    private var isWide: Bool { hSize == .regular }

    @State private var picking: AirportField?
    @State private var editingDate: DateField?
    @State private var showOptions = false
    @State private var showTravelers = false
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
                    board
                        .padding(.top, 56)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    composer
                    board.padding(.top, 8)
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 32)
            }
        }
        .scrollIndicators(.hidden)
        .screenBackground()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onChange(of: model.departDate) { model.departDateChanged() }
        .onAppear {
            stage?.show(nil)
            stage?.setTicket(origin: model.origin, destination: model.destination)
        }
        .onChange(of: model.origin?.code) { stage?.setTicket(origin: model.origin, destination: model.destination) }
        .onChange(of: model.destination?.code) { stage?.setTicket(origin: model.origin, destination: model.destination) }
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
        .sheet(isPresented: $showTravelers) {
            TravelersSheet(passengers: $model.passengers, cabin: $model.cabin)
        }
    }

    /// Header, ticket and the Search button.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ticket
            Button("Search flights") { runSearch() }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canSearch)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            // Panel-sized title: the map above already does the big moment.
            Text("Where to?")
                .font(.title2.weight(.semibold))
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 8)
            travelersPill
            Menu {
                Picker("Trip", selection: $model.isRoundTrip.animation(Theme.spring)) {
                    Text("Round trip").tag(true)
                    Text("One way").tag(false)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.isRoundTrip ? "Round" : "One way")
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Theme.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
            }
            .fixedSize()
            .sensoryFeedback(.selection, trigger: model.isRoundTrip)
        }
        .padding(.top, 4)
    }

    private var travelersPill: some View {
        Button { showTravelers = true } label: {
            // Drops the cabin name when space is tight instead of cutting it.
            ViewThatFits(in: .horizontal) {
                travelersLabel(showCabin: true)
                travelersLabel(showCabin: false)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(model.passengers.summary), \(model.cabin.title)")
    }

    private func travelersLabel(showCabin: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: model.passengers.total > 1 ? "person.2.fill" : "person.fill")
                .font(.caption)
            Text(showCabin ? "\(model.passengers.total) · \(model.cabin.title)" : "\(model.passengers.total)")
        }
        .fixedSize()
    }

    // MARK: Ticket

    /// Your airlines' colors across the top of the ticket.
    private var stripeCodes: [String] {
        var seen = Set<String>()
        return prefs.settings.favoriteAirlines.filter { seen.insert($0).inserted }.prefix(4).map { $0 }
    }

    private var ticket: some View {
        VStack(spacing: 0) {
            LiveryStripe(codes: stripeCodes)

            airportRow(label: "From", airport: model.origin) { picking = .origin }
                .padding(.top, 4)

            ZStack(alignment: .trailing) {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 60)
                Button {
                    withAnimation(Theme.spring) {
                        model.swap()
                        swapTurns += 180
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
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
                .padding(.trailing, Theme.cardPadding)
            }
            .frame(height: 1)
            .zIndex(1)

            airportRow(label: "To", airport: model.destination) { picking = .destination }

            TicketTear()

            HStack(alignment: .top, spacing: 8) {
                dateCell(label: "Depart", value: model.departDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                         alignment: .leading) { editingDate = .depart }
                if model.isRoundTrip {
                    dateCell(label: "Return", value: model.returnDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                             alignment: .leading) { editingDate = .returning }
                } else {
                    dateCell(label: "Return", value: "Add", muted: true, alignment: .leading) {
                        withAnimation(Theme.spring) { model.isRoundTrip = true }
                    }
                }
                dateCell(label: model.includeNearby ? "Options · nearby" : "Options", value: timesSummary,
                         alignment: .trailing) { showOptions = true }
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .background(Color(hex: 0x141418), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var timesSummary: String {
        let timesSet = !model.outboundWindow.isEmpty || (model.isRoundTrip && !model.returnWindow.isEmpty)
        return timesSet ? "Custom times" : "Any time"
    }

    private func airportRow(label: String, airport: Airport?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(minWidth: 32, alignment: .leading)
                SplitFlapText(text: airport?.code ?? "···", size: 30, style: .ticket)
                    .opacity(airport == nil ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(airport.map { $0.city ?? $0.name } ?? "Choose airport")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if let airport, airport.city != nil {
                        Text(airport.name)
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 48)
            }
            .padding(.horizontal, Theme.cardPadding)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
        .accessibilityLabel("\(label): \(airport?.name ?? "choose airport")")
    }

    private func dateCell(label: String, value: String, muted: Bool = false, alignment: HorizontalAlignment,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: alignment, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                Text(value)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(muted ? Theme.tertiary : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    // MARK: Board

    private var boardRows: [RecentSavedList.Row] {
        var rows: [RecentSavedList.Row] = []
        var routes = Set<String>()
        for trip in library.upcoming.prefix(4) {
            let status: (String, Color)
            if trip.unavailable {
                status = ("Gone", Theme.tertiary)
            } else if let change = trip.priceChange {
                status = ((change > 0 ? "▲ " : "▼ ") + Format.price(abs(change), currency: trip.currency),
                          change > 0 ? Theme.priceUp : Theme.priceDown)
            } else {
                status = ("Saved", Theme.secondary)
            }
            routes.insert("\(trip.origin)-\(trip.destination)-\(trip.departureDate?.iso ?? "")")
            rows.append(RecentSavedList.Row(
                id: trip.id.uuidString,
                airline: trip.mainAirline,
                origin: trip.origin,
                destination: trip.destination,
                dates: Self.dates(trip.departureDate, trip.returnDate),
                fare: Format.price(trip.currentPrice, currency: trip.currency),
                status: status.0,
                statusColor: status.1,
                open: { path.append(.summary(trip.query, trip.flights)) },
                remove: nil
            ))
        }
        for (i, recent) in library.recents.enumerated() where rows.count < 6 {
            let key = "\(recent.origin)-\(recent.destination)-\(recent.departure.iso)"
            guard !routes.contains(key) else { continue }
            routes.insert(key)
            rows.append(RecentSavedList.Row(
                id: recent.id,
                airline: nil,
                origin: recent.origin,
                destination: recent.destination,
                dates: Self.dates(recent.departure, recent.returnDate),
                fare: "",
                status: recent.departure < LocalDate(Date()) ? "Past" : "Recent",
                statusColor: Theme.tertiary,
                open: { apply(recent) },
                remove: { withAnimation(Theme.spring) { library.removeRecents(at: IndexSet(integer: i)) } }
            ))
        }
        return rows
    }

    private static func dates(_ depart: LocalDate?, _ ret: LocalDate?) -> String {
        guard let depart else { return "" }
        if let ret { return "\(depart.shortString) – \(ret.shortString)" }
        return "\(depart.shortString) · One way"
    }

    private var checkedNote: String? {
        guard let last = library.upcoming.compactMap(\.lastChecked).max() else { return nil }
        return "Prices checked \(last.formatted(date: .omitted, time: .shortened))"
    }

    private var board: some View {
        VStack(alignment: .leading, spacing: 0) {
            ListSectionHeader(title: "Recent and saved", note: checkedNote)
            RecentSavedList(rows: boardRows)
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
