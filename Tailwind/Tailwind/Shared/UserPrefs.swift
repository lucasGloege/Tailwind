import FlightKit
import Foundation
import Observation

/// Everything the user sets in onboarding / Settings, saved on the phone.
struct UserSettings: Codable, Equatable {
    var hasOnboarded = false
    /// IATA codes, in the order picked. The first pre-fills "From".
    var homeAirports: [String] = []
    /// IATA codes of preferred airlines.
    var favoriteAirlines: [String] = []
    var tolerance: PremiumTolerance = .amount(50)

    var airlinePreference: AirlinePreference {
        AirlinePreference(airlines: Set(favoriteAirlines), tolerance: tolerance)
    }
}

@Observable
final class UserPrefs {
    private static let key = "userSettings.v1"

    var settings: UserSettings

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(UserSettings.self, from: data) {
            settings = saved
        } else {
            settings = UserSettings()
        }
    }

    /// Called whenever `settings` changes (see RootView).
    func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    func toggleAirline(_ code: String) {
        if let i = settings.favoriteAirlines.firstIndex(of: code) {
            settings.favoriteAirlines.remove(at: i)
        } else {
            settings.favoriteAirlines.append(code)
        }
    }

    func toggleHomeAirport(_ code: String) {
        if let i = settings.homeAirports.firstIndex(of: code) {
            settings.homeAirports.remove(at: i)
        } else {
            settings.homeAirports.append(code)
        }
    }
}
