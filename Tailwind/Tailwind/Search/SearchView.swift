import FlightKit
import SwiftUI

struct SearchView: View {
    @Bindable var model: SearchModel
    @Binding var path: [Route]
    @Environment(LibraryStore.self) private var library

    @State private var picking: AirportField?
    @State private var editingDate: DateField?
    @State private var editingTimes: Leg?
    @State private var swapTurns = 0.0

    enum AirportField: String, Identifiable {
        case origin, destination
        var id: String { rawValue }
    }

    enum DateField: String, Identifiable {
        case depart, returning
        var id: String { rawValue }
    }

    enum Leg: String, Identifiable {
        case outbound, returning
        var id: String { rawValue }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Where to?")
                    .font(.largeTitle.weight(.semibold))
                    .padding(.top, 8)

                PillSegmented(
                    options: [(value: true, title: "Round trip"), (value: false, title: "One way")],
                    selection: $model.isRoundTrip
                )

                airportsCard
                datesCard
                optionChips

                Button("Search flights") { runSearch() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canSearch)
                    .padding(.top, 4)

                if !library.recents.isEmpty {
                    recents.padding(.top, 12)
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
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
        .sheet(item: $editingTimes) { leg in
            NavigationStack {
                TimeWindowEditor(
                    title: leg == .outbound ? (model.isRoundTrip ? "Outbound times" : "Flight times") : "Return times",
                    window: leg == .outbound ? $model.outboundWindow : $model.returnWindow
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { editingTimes = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: Airports

    private var airportsCard: some View {
        ZStack(alignment: .trailing) {
            VStack(spacing: 0) {
                airportRow(label: "From", airport: model.origin) { picking = .origin }
                CardDivider(leading: 68)
                airportRow(label: "To", airport: model.destination) { picking = .destination }
            }
            .card()

            Button {
                withAnimation(Theme.spring) {
                    model.swap()
                    swapTurns += 180
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Theme.raised, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                    .rotationEffect(.degrees(swapTurns))
            }
            .buttonStyle(PressableStyle(scale: 0.94))
            .padding(.trailing, 16)
            .accessibilityLabel("Swap airports")
            .sensoryFeedback(.impact(weight: .light), trigger: swapTurns)
        }
    }

    private func airportRow(label: String, airport: Airport?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(label)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 40, alignment: .leading)
                if let airport {
                    Text(airport.code)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    Text(airport.city ?? airport.name)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                } else {
                    Text("Choose airport")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 56)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
    }

    // MARK: Dates

    private var datesCard: some View {
        HStack(spacing: 0) {
            dateCell(label: "Depart", date: model.departDate) { editingDate = .depart }
            if model.isRoundTrip {
                Rectangle().fill(Theme.separator).frame(width: 1).padding(.vertical, 12)
                    .transition(.opacity)
                dateCell(label: "Return", date: model.returnDate) { editingDate = .returning }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .card()
        .animation(Theme.spring, value: model.isRoundTrip)
    }

    private func dateCell(label: String, date: Date, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Theme.secondary)
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    // MARK: Options

    private var optionChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Chip(
                    title: (model.isRoundTrip ? "Out · " : "") + TimeWindowText.summary(model.outboundWindow),
                    systemImage: "clock",
                    active: !model.outboundWindow.isEmpty
                ) { editingTimes = .outbound }

                if model.isRoundTrip {
                    Chip(
                        title: "Back · " + TimeWindowText.summary(model.returnWindow),
                        systemImage: "clock",
                        active: !model.returnWindow.isEmpty
                    ) { editingTimes = .returning }
                    .transition(.scale.combined(with: .opacity))
                }

                Chip(
                    title: "Nearby airports",
                    systemImage: model.includeNearby ? "checkmark" : "plus",
                    active: model.includeNearby
                ) {
                    withAnimation(Theme.snappy) { model.includeNearby.toggle() }
                }
                .sensoryFeedback(.selection, trigger: model.includeNearby)
            }
            .animation(Theme.spring, value: model.isRoundTrip)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    // MARK: Recent

    private var recents: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Recent", trailing: AnyView(
                Button("Clear") { withAnimation(Theme.spring) { library.clearRecents() } }
                    .font(.subheadline)
            ))
            VStack(spacing: 0) {
                ForEach(Array(library.recents.prefix(6).enumerated()), id: \.element.id) { i, recent in
                    if i > 0 { CardDivider(leading: 44) }
                    Button { apply(recent) } label: { recentRow(recent) }
                        .buttonStyle(PressableStyle(scale: 0.99))
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                withAnimation(Theme.spring) { library.removeRecents(at: IndexSet(integer: i)) }
                            }
                        }
                }
            }
            .card()
        }
    }

    private func recentRow(_ recent: RecentSearch) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            Text("\(recent.origin) → \(recent.destination)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            Text(recentDates(recent))
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.rowHeight)
        .contentShape(Rectangle())
    }

    private func recentDates(_ r: RecentSearch) -> String {
        if let ret = r.returnDate { return "\(r.departure.shortString) – \(ret.shortString)" }
        return "\(r.departure.shortString) · One way"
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

    /// Fill the form from a recent search. Dates in the past are left as they are.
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
        .presentationDetents([.height(470)])
    }
}
