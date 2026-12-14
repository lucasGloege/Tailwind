import FlightKit
import Foundation
import Network

/// Whether the phone can reach the internet, for screens that wait to retry.
/// Off the main actor: the monitor calls back on its own queue.
nonisolated enum Connectivity {
    /// Returns when the connection comes back: the first time the phone goes
    /// from no connection to a usable one. If it seems connected already, it
    /// waits for the next drop and return, so a search that failed anyway
    /// doesn't retry in a loop. Returns early if the task is cancelled.
    static func waitUntilBackOnline() async {
        let monitor = NWPathMonitor()
        let paths = AsyncStream<NWPath> { continuation in
            monitor.pathUpdateHandler = { @Sendable path in continuation.yield(path) }
            continuation.onTermination = { @Sendable _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "Connectivity"))
        }
        var wasOffline = false
        for await path in paths {
            if path.status == .satisfied {
                if wasOffline { return }
            } else {
                wasOffline = true
            }
        }
    }
}

/// A search that didn't come back, in words for the Results screen.
struct SearchFailure: Equatable {
    let title: String
    let message: String
    let systemImage: String
    /// Retrying is pointless until the connection is back.
    let isOffline: Bool

    init(_ error: Error) {
        switch error as? FlightSearchError {
        case .offline:
            title = "You're offline"
            message = "Flights load as soon as you're back online."
            systemImage = "wifi.slash"
            isOffline = true
        case .unreachable:
            title = "Google Flights isn't answering"
            message = "Check your connection and try again."
            systemImage = "antenna.radiowaves.left.and.right.slash"
            isOffline = false
        case .throttled, .verificationRequired:
            title = "Too many searches"
            message = "Google is slowing searches down for a bit. Wait a few minutes, or switch between Wi-Fi and cellular."
            systemImage = "hourglass"
            isOffline = false
        case let known?:
            title = "Couldn't load flights"
            message = known.localizedDescription
            systemImage = "exclamationmark.triangle"
            isOffline = false
        case nil:
            title = "Couldn't load flights"
            message = error.localizedDescription
            systemImage = "exclamationmark.triangle"
            isOffline = false
        }
    }
}
