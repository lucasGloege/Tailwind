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
    /// The maps behind Search and Trips.
    @State private var searchStage = MapStage(mode: .search)
    @State private var tripsStage = MapStage(mode: .trips)
    @Namespace private var zoom

    /// Tapping the tab you're already on takes you back to its first screen.
    private var tabSelection: Binding<AppTab> {
        Binding(get: { tab }, set: { new in
            if new == tab {
                withAnimation(Theme.spring) {
                    switch new {
                    // At the first screen already: start the search over.
                    case .search: if searchPath.isEmpty { search.startOver() } else { searchPath = [] }
                    case .saved: savedPath = []
                    case .ask: askPath = []
                    case .settings: break
                    }
                }
            }
            tab = new
        })
    }

    private var showOnboarding: Binding<Bool> {
        Binding(get: { !prefs.settings.hasOnboarded }, set: { _ in })
    }

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
                MapScreen(stage: searchStage, initial: .low) {
                    NavigationStack(path: $searchPath) {
                        SearchView(model: search, path: $searchPath)
                            .mapPanelContent()
                            .navigationDestination(for: Route.self) { route in
                                destination(route, search: search)
                                    .mapPanelContent()
                                    .toolbar { if searchPath.count > 1 { closeButton { searchPath = [] } } }
                            }
                    }
                }
            }
            if prefs.settings.askEnabled {
                Tab("Ask", systemImage: "sparkles", value: AppTab.ask) {
                    NavigationStack(path: $askPath) {
                        AskView(path: $askPath)
                            .navigationDestination(for: Route.self) { destination($0) }
                    }
                }
            }
            Tab("Trips", systemImage: "suitcase", value: AppTab.saved) {
                MapScreen(stage: tripsStage) {
                    NavigationStack(path: $savedPath) {
                        SavedView(path: $savedPath)
                            .mapPanelContent()
                            .navigationDestination(for: Route.self) { route in
                                destination(route)
                                    .mapPanelContent()
                                    .toolbar { if savedPath.count > 1 { closeButton { savedPath = [] } } }
                            }
                    }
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
            SoundFX.warmUp()
            // The airport and airline lists (~9,000 rows) load on first use;
            // load them now in the background so the first search or map
            // route doesn't stop to read them.
            Task.detached(priority: .utility) { Directory.warmUp() }
            openLinkedTrip()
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

    /// ✕ back to the first screen of the tab, from anywhere in its stack.
    private func closeButton(_ action: @escaping () -> Void) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Back to start", systemImage: "xmark") {
                withAnimation(Theme.spring) { action() }
            }
            .labelStyle(.iconOnly)
        }
    }

    /// `search` is the Search tab's ticket, kept in step when results move to a nearby day.
    @ViewBuilder
    private func destination(_ route: Route, search: SearchModel? = nil) -> some View {
        switch route {
        case let .outbound(query, includeNearby):
            ResultsView(query: query, outbound: nil, includeNearby: includeNearby,
                        onDatesChange: search.map { model in
                            { (q: FlightQuery) in model.showDates(of: q) }
                        })
        case let .returns(query, outbound):
            ResultsView(query: query, outbound: outbound)
        case let .summary(query, flights):
            TripSummaryView(query: query, flights: flights)
                .zoomDestination(id: flights.last?.id ?? "")
        }
    }

    /// A notification or the widget asked for a saved trip.
    /// Opens the trip a tapped notification or widget points to. Called on
    /// launch too: tapping a notification that starts the app sets the link
    /// before any view exists, so the change alone never fired.
    private func openLinkedTrip() {
        guard let id = deepLink.tripID else { return }
        deepLink.tripID = nil
        tab = .saved
        guard let trip = library.trip(id) else { return }
        // Switch tabs first, then push on the next turn of the run loop, so
        // the Trips stack (and its map) exists before it navigates.
        Task { @MainActor in
            await Task.yield()
            savedPath = [.summary(trip.query, trip.flights)]
        }
    }

    /// Pre-fill "From" with your home airports, all searched together.
    private func applyHomeAirport(force: Bool = false) {
        guard let home = AirportChoice.home(prefs.settings.homeAirports) else { return }
        if force || search.from == nil { search.from = home }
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
