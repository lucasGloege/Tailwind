import BackgroundTasks
import Foundation

/// Checks saved trips' prices while the app is closed. iOS decides exactly
/// when this runs (usually a few times a day); we ask for every ~4 hours.
enum BackgroundRefresh {
    static let identifier = "com.lucasgloege.tailwind.refresh"

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        Task { try? await BGTaskScheduler.shared.submitTaskRequest(request) }
    }

    /// One background run: a few trips (least recently checked first), plus
    /// nearby airports once a day, then notifications.
    static func run() async {
        schedule()
        let library = LibraryStore.shared
        let alerts = await library.refreshPrices(limit: 4, checkNearby: true)
        Notifier.post(alerts)
        Notifier.sendDigestIfDue(trips: library.upcoming)
    }
}
