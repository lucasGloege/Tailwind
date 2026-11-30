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
    /// Which notifications to send.
    var alerts = AlertSettings()
    /// Save chime and tear sound. Off by default.
    var soundEffects = false
    /// Ask Tailwind tab on or off (chosen in onboarding).
    var askEnabled = true
    /// Ask always plans around your calendar (otherwise only when you mention it).
    var askUsesCalendar = false
    /// Calendar identifiers Ask reads busy time from; empty = all.
    var askCalendars: [String] = []

    var airlinePreference: AirlinePreference {
        AirlinePreference(airlines: Set(favoriteAirlines), tolerance: tolerance)
    }

    init() {}

    // Every key is optional so older saved settings still load after new
    // settings are added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasOnboarded = try c.decodeIfPresent(Bool.self, forKey: .hasOnboarded) ?? false
        homeAirports = try c.decodeIfPresent([String].self, forKey: .homeAirports) ?? []
        favoriteAirlines = try c.decodeIfPresent([String].self, forKey: .favoriteAirlines) ?? []
        tolerance = (try? c.decodeIfPresent(PremiumTolerance.self, forKey: .tolerance)) ?? .amount(50)
        alerts = (try? c.decodeIfPresent(AlertSettings.self, forKey: .alerts)) ?? AlertSettings()
        soundEffects = try c.decodeIfPresent(Bool.self, forKey: .soundEffects) ?? false
        askEnabled = try c.decodeIfPresent(Bool.self, forKey: .askEnabled) ?? true
        askUsesCalendar = try c.decodeIfPresent(Bool.self, forKey: .askUsesCalendar) ?? false
        askCalendars = try c.decodeIfPresent([String].self, forKey: .askCalendars) ?? []
    }
}

/// Notification switches. Everything is on except the Sunday digest.
struct AlertSettings: Codable, Equatable {
    var priceDrop = true
    var targetPrice = true
    var priceJump = true
    var nearby = true
    var bookingNudge = true
    var countdown = true
    var checkIn = true
    var digest = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        priceDrop = try c.decodeIfPresent(Bool.self, forKey: .priceDrop) ?? true
        targetPrice = try c.decodeIfPresent(Bool.self, forKey: .targetPrice) ?? true
        priceJump = try c.decodeIfPresent(Bool.self, forKey: .priceJump) ?? true
        nearby = try c.decodeIfPresent(Bool.self, forKey: .nearby) ?? true
        bookingNudge = try c.decodeIfPresent(Bool.self, forKey: .bookingNudge) ?? true
        countdown = try c.decodeIfPresent(Bool.self, forKey: .countdown) ?? true
        checkIn = try c.decodeIfPresent(Bool.self, forKey: .checkIn) ?? true
        digest = try c.decodeIfPresent(Bool.self, forKey: .digest) ?? false
    }
}

@Observable
final class UserPrefs {
    /// One instance for the app and its background work.
    static let shared = UserPrefs()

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
