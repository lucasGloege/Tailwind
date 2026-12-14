import FlightKit
import Foundation

/// A failed search, said the way a person would want to hear it: what went
/// wrong, what to do about it, and a symbol that matches.
struct SearchFailure: Equatable {
    let title: String
    let message: String
    let systemImage: String

    init(title: String, message: String, systemImage: String) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
    }

    init(_ error: Error) {
        if let url = error as? URLError {
            self = Self.network(url)
        } else if let search = error as? FlightSearchError {
            self = Self.google(search)
        } else {
            self.init(title: "Couldn't load flights",
                      message: error.localizedDescription,
                      systemImage: "exclamationmark.triangle")
        }
    }

    /// True when the phone has no connection, so background work can stop
    /// early instead of timing out on every trip.
    static func isOffline(_ error: Error) -> Bool {
        guard let url = error as? URLError else { return false }
        return offlineCodes.contains(url.code)
    }

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
        .internationalRoamingOff, .cannotFindHost, .dnsLookupFailed,
    ]

    private static func network(_ error: URLError) -> SearchFailure {
        if offlineCodes.contains(error.code) {
            return SearchFailure(title: "You're offline",
                                 message: "Connect to Wi‑Fi or cellular data, then try again.",
                                 systemImage: "wifi.slash")
        }
        if error.code == .timedOut {
            return SearchFailure(title: "Google Flights is slow",
                                 message: "The search took too long to answer. Try again in a moment.",
                                 systemImage: "hourglass")
        }
        return SearchFailure(title: "Couldn't reach Google Flights",
                             message: "Check your connection and try again.",
                             systemImage: "exclamationmark.icloud")
    }

    private static func google(_ error: FlightSearchError) -> SearchFailure {
        let message = error.errorDescription ?? "Try again in a moment."
        switch error {
        case .throttled, .verificationRequired:
            return SearchFailure(title: "Too many searches", message: message, systemImage: "hourglass")
        case .invalidQuery:
            return SearchFailure(title: "Check your search", message: message, systemImage: "magnifyingglass")
        default:
            return SearchFailure(title: "Couldn't load flights", message: message, systemImage: "exclamationmark.triangle")
        }
    }
}
