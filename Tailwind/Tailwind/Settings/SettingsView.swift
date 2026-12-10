import FlightKit
import SwiftUI

struct SettingsView: View {
    @Environment(UserPrefs.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    /// Show a Done button (when presented as a sheet).
    var showsDone = true
    /// The setting open on the right page (iPhone Duo open).
    @State private var page: Page?

    /// The settings that open a screen of their own.
    enum Page: Hashable {
        case airports, airlines, tolerance, appIcon
    }

    var body: some View {
        // On iPhone Duo open the list fills the left page and the setting
        // you tap opens on the right one; everywhere else it pushes.
        FoldPages {
            NavigationStack {
                // The stack inherits the sideways tab bar's trailing safe
                // area from UIKit even though this page ends at the fold.
                list(paged: true)
                    .ignoresSafeArea(.container, edges: .horizontal)
            }
        } trailing: {
            NavigationStack {
                if let page { detail(page) } else { pickPrompt }
            }
        } single: {
            NavigationStack {
                list(paged: false)
                    .navigationDestination(for: Page.self) { detail($0) }
            }
        }
    }

    /// A row that opens `target`: on the right page when the list has the
    /// left one to itself, pushed otherwise.
    @ViewBuilder
    private func row<Label: View>(_ target: Page, paged: Bool, @ViewBuilder label: () -> Label) -> some View {
        if paged {
            Button { page = target } label: {
                HStack {
                    label()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                .contentShape(Rectangle())
            }
            .foregroundStyle(.primary)
            .listRowBackground(page == target ? Theme.raised : nil)
        } else {
            NavigationLink(value: target, label: label)
        }
    }

    @ViewBuilder
    private func detail(_ page: Page) -> some View {
        switch page {
        case .airports:
            HomeAirportsPicker()
                .padding(.horizontal)
                .navigationTitle("Home airports")
                .navigationBarTitleDisplayMode(.inline)
        case .airlines:
            AirlinePickerGrid()
                .padding(.horizontal)
                .navigationTitle("Your airlines")
                .navigationBarTitleDisplayMode(.inline)
        case .tolerance:
            ToleranceEditor()
                .padding(24)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Premium tolerance")
                .navigationBarTitleDisplayMode(.inline)
        case .appIcon:
            AppIconPicker()
        }
    }

    /// The right page before you pick a setting.
    private var pickPrompt: some View {
        VStack(spacing: 10) {
            Image(systemName: "gearshape")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Theme.tertiary)
            Text("Pick a setting to change it here.")
                .font(.callout)
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }

    private func list(paged: Bool) -> some View {
        List {
            Section("Home airports") {
                row(.airports, paged: paged) {
                    LabeledContent("Airports",
                                   value: prefs.settings.homeAirports.isEmpty ? "None" : prefs.settings.homeAirports.joined(separator: ", "))
                }
            }

            Section {
                row(.airlines, paged: paged) {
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
                row(.tolerance, paged: paged) {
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
            } header: {
                Text("Ask Tailwind")
            } footer: {
                Text(AskAI.unavailableReason ?? "Runs on Apple Intelligence on your iPhone.")
            }

            Section {
                row(.appIcon, paged: paged) {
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
                alertToggle("Trip countdown", \.countdown)
                alertToggle("Check-in reminder", \.checkIn)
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
        .listStyle(.insetGrouped)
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
