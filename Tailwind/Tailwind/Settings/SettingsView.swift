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
