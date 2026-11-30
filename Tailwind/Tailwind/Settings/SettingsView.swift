import FlightKit
import SwiftUI

struct SettingsView: View {
    @Environment(UserPrefs.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    /// Show a Done button (when presented as a sheet).
    var showsDone = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Home airports") {
                    NavigationLink {
                        HomeAirportsPicker()
                            .padding(.horizontal)
                            .navigationTitle("Home airports")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Airports",
                                       value: prefs.settings.homeAirports.isEmpty ? "None" : prefs.settings.homeAirports.joined(separator: ", "))
                    }
                }

                Section {
                    NavigationLink {
                        AirlinePickerGrid()
                            .padding(.horizontal)
                            .navigationTitle("Your airlines")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HStack {
                            Text("Airlines")
                            Spacer()
                            HStack(spacing: -8) {
                                ForEach(prefs.settings.favoriteAirlines.prefix(5), id: \.self) { code in
                                    AirlineLogo(code: code, size: 26)
                                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(.systemBackground), lineWidth: 2))
                                }
                            }
                            if prefs.settings.favoriteAirlines.isEmpty {
                                Text("None").foregroundStyle(.secondary)
                            }
                        }
                    }
                    NavigationLink {
                        ToleranceEditor()
                            .padding(24)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .navigationTitle("Premium tolerance")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LabeledContent("Pay extra for them", value: toleranceText)
                    }
                } header: {
                    Text("Your airlines")
                } footer: {
                    Text("Flights on your airlines show first when they're within this amount of the cheapest fare.")
                }

                Section {
                    Toggle("Ask Tailwind", isOn: Binding(
                        get: { prefs.settings.askEnabled },
                        set: { prefs.settings.askEnabled = $0 }))
                        .tint(Theme.accent)
                    if prefs.settings.askEnabled {
                        Toggle("Always plan around my calendar", isOn: Binding(
                            get: { prefs.settings.askUsesCalendar },
                            set: { on in
                                prefs.settings.askUsesCalendar = on
                                if on { Task { await CalendarReader.requestAccess() } }
                            }))
                            .tint(Theme.accent)
                        NavigationLink {
                            CalendarChoice()
                        } label: {
                            LabeledContent("Calendars", value: prefs.settings.askCalendars.isEmpty ? "All" : "\(prefs.settings.askCalendars.count)")
                        }
                    }
                } header: {
                    Text("Ask Tailwind")
                } footer: {
                    Text(AskAI.unavailableReason ?? "Runs on Apple Intelligence on your iPhone. Ask only reads when you're busy, never event details, and only from the calendars you pick.")
                }

                Section {
                    NavigationLink {
                        AppIconPicker()
                    } label: {
                        HStack {
                            Text("App icon")
                            Spacer()
                            Image(AppIconChoice.current.preview)
                                .resizable()
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                    Toggle("Sound effects", isOn: Binding(
                        get: { prefs.settings.soundEffects },
                        set: { prefs.settings.soundEffects = $0; if $0 { SoundFX.chime.play() } }))
                        .tint(Theme.accent)
                } header: {
                    Text("Look and feel")
                } footer: {
                    Text("A chime when you save, a rip when you tear to book. Follows your silent switch.")
                }

                Section {
                    alertToggle("Price drops", \.priceDrop)
                    alertToggle("Target price reached", \.targetPrice)
                    alertToggle("Price jumps", \.priceJump)
                    alertToggle("Cheaper from nearby airports", \.nearby)
                    alertToggle("Booking nudge, 3 weeks out", \.bookingNudge)
                    alertToggle("Trip countdown", \.countdown)
                    alertToggle("Check-in reminder", \.checkIn)
                    alertToggle("Sunday digest", \.digest)
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Prices are checked in the background a few times a day, when iOS allows. Countdown and check-in reminders are for trips you mark as booked.")
                }

                Section {
                    LabeledContent("Version", value: appVersion)
                } header: {
                    Text("About")
                } footer: {
                    Text("Tailwind shows prices and flights from Google Flights. Prices can change until you book. Not affiliated with Google.")
                }

                Section {
                    Button("Run setup again") {
                        prefs.settings.hasOnboarded = false
                        if showsDone { dismiss() }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(showsDone ? .inline : .large)
            .toolbar {
                if showsDone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
    }

    private func alertToggle(_ title: String, _ key: WritableKeyPath<AlertSettings, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { prefs.settings.alerts[keyPath: key] },
            set: { on in
                prefs.settings.alerts[keyPath: key] = on
                if on { Task { await Notifier.requestPermissionIfNeeded() } }
                Notifier.scheduleTripReminders(for: LibraryStore.shared.upcoming)
            }))
            .tint(Theme.accent)
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var toleranceText: String {
        switch prefs.settings.tolerance {
        case let .amount(v): return v == 0 ? "Nothing" : "Up to $\(Int(v))"
        case let .percent(v): return v == 0 ? "Nothing" : "Up to \(Int(v))%"
        }
    }
}

/// Which calendars Ask reads busy time from.
private struct CalendarChoice: View {
    @Environment(UserPrefs.self) private var prefs
    @State private var calendars: [(id: String, title: String, color: Color)] = []
    @State private var hasAccess = CalendarReader.hasAccess

    var body: some View {
        List {
            if !hasAccess {
                Section {
                    Button("Allow calendar access") {
                        Task {
                            hasAccess = await CalendarReader.requestAccess()
                            load()
                        }
                    }
                } footer: {
                    Text("Ask uses this to suggest flights that fit around work shifts and plans.")
                }
            } else {
                Section {
                    ForEach(calendars.indices, id: \.self) { i in
                        let c = calendars[i]
                        Button {
                            toggle(c.id)
                        } label: {
                            HStack {
                                Circle().fill(c.color).frame(width: 10, height: 10)
                                Text(c.title).foregroundStyle(.primary)
                                Spacer()
                                if prefs.settings.askCalendars.contains(c.id) {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                } footer: {
                    Text(prefs.settings.askCalendars.isEmpty ? "None picked, so Ask uses all of them." : "Ask only reads busy time from these.")
                }
            }
        }
        .navigationTitle("Calendars")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        calendars = CalendarReader.calendars().map { (id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor)) }
    }

    private func toggle(_ id: String) {
        if let i = prefs.settings.askCalendars.firstIndex(of: id) {
            prefs.settings.askCalendars.remove(at: i)
        } else {
            prefs.settings.askCalendars.append(id)
        }
    }
}
