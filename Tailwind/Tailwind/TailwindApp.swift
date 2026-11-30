import FlightKit
import SwiftUI
import UIKit
import UserNotifications

/// One shared engine for the whole app.
let flightClient = FlightSearchClient()

@main
struct TailwindApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .onChange(of: scenePhase) {
            if scenePhase == .background { BackgroundRefresh.schedule() }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run()
        }
    }
}

/// Screens pushed inside a tab's navigation stack.
enum Route: Hashable {
    /// Outbound options (or the whole board for one-way).
    case outbound(FlightQuery, includeNearby: Bool)
    /// Return options for a chosen outbound.
    case returns(FlightQuery, Flight)
    /// The picked itinerary, ready to book.
    case summary(FlightQuery, [Flight])
    /// Saved trips side by side.
    case compare([SavedTrip])
}

enum AppTab: Hashable {
    case search, ask, saved, settings
}

struct RootView: View {
    @State private var tab: AppTab = .search
    @State private var searchPath: [Route] = []
    @State private var savedPath: [Route] = []
    @State private var askPath: [Route] = []
    @State private var search = SearchModel()
    @State private var prefs = UserPrefs.shared
    @State private var library = LibraryStore.shared
    @State private var deepLink = DeepLink.shared
    @Namespace private var zoom

    private var showOnboarding: Binding<Bool> {
        Binding(get: { !prefs.settings.hasOnboarded }, set: { _ in })
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                NavigationStack(path: $searchPath) {
                    SearchView(model: search, path: $searchPath)
                        .navigationDestination(for: Route.self, destination: destination)
                }
            }
            if prefs.settings.askEnabled {
                Tab("Ask", systemImage: "sparkles", value: AppTab.ask) {
                    NavigationStack(path: $askPath) {
                        AskView(path: $askPath)
                            .navigationDestination(for: Route.self, destination: destination)
                    }
                }
            }
            Tab("Trips", systemImage: "suitcase", value: AppTab.saved) {
                NavigationStack(path: $savedPath) {
                    SavedView(path: $savedPath)
                        .navigationDestination(for: Route.self, destination: destination)
                }
            }
            .badge(library.unseenAlerts)
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(showsDone: false)
            }
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .environment(\.zoomNamespace, zoom)
        .environment(prefs)
        .environment(library)
        .onAppear {
            applyHomeAirport()
            WidgetBridge.publish(library.upcoming)
        }
        .onOpenURL { deepLink.handle($0) }
        .onChange(of: tab) { if tab == .saved { library.clearUnseen() } }
        .onChange(of: deepLink.tripID) { openLinkedTrip() }
        .onChange(of: prefs.settings) { prefs.persist() }
        .fullScreenCover(isPresented: showOnboarding) {
            OnboardingView {
                prefs.settings.hasOnboarded = true
                applyHomeAirport(force: true)
                tab = .search
            }
            .environment(prefs)
            .tint(Theme.accent)
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled()
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case let .outbound(query, includeNearby):
            ResultsView(query: query, outbound: nil, includeNearby: includeNearby)
        case let .returns(query, outbound):
            ResultsView(query: query, outbound: outbound)
        case let .summary(query, flights):
            TripSummaryView(query: query, flights: flights)
                .zoomDestination(id: flights.last?.id ?? "")
        case let .compare(trips):
            CompareView(trips: trips)
        }
    }

    /// A notification or the widget asked for a saved trip.
    private func openLinkedTrip() {
        guard let id = deepLink.tripID else { return }
        deepLink.tripID = nil
        guard let trip = library.trip(id) else { tab = .saved; return }
        tab = .saved
        savedPath = [.summary(trip.query, trip.flights)]
    }

    /// Pre-fill "From" with the first home airport.
    private func applyHomeAirport(force: Bool = false) {
        guard let code = prefs.settings.homeAirports.first, let airport = Directory.airport(code) else { return }
        if force || search.origin == nil { search.origin = airport }
    }
}

/// Portrait-only on regular iPhones; free rotation on iPhone Duo.
final class AppDelegate: NSObject, UIApplicationDelegate {
    private let notificationRouter = NotificationRouter()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = notificationRouter
        return true
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Device.isFoldable(window: window) ? .allButUpsideDown : .portrait
    }
}

enum Device {
    /// iPhone Duo's displays (inner and outer) share a squarish ~1.4:1 aspect;
    /// every other iPhone is around 2.1:1 or taller.
    static func isFoldable(window: UIWindow?) -> Bool {
        guard let screen = window?.windowScene?.screen else { return false }
        let b = screen.bounds
        let long = max(b.width, b.height), short = min(b.width, b.height)
        return short > 0 && long / short < 1.6
    }
}
