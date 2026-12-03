import CoreLocation
import FlightKit
import MapKit
import SwiftUI

// MARK: - Stage

/// What the map behind a tab should show. Screens in the panel update it;
/// the map animates to match.
@Observable
final class MapStage {
    enum Mode { case search, trips }

    let mode: Mode
    /// The search ticket's airports.
    private(set) var origin: Airport?
    private(set) var destination: Airport?
    /// Other airports searched with them (SJC with SFO, MDW with ORD).
    private(set) var originAlso: [Airport] = []
    private(set) var destinationAlso: [Airport] = []
    /// A specific trip being looked at (results row picked, trip screen).
    private(set) var focus: [Flight]?
    /// Every saved trip (Trips tab).
    var allTrips: [SavedTrip] = []

    init(mode: Mode) { self.mode = mode }

    func setTicket(origin: Airport?, destination: Airport?) {
        setTicket(from: origin.map { [$0] } ?? [], to: destination.map { [$0] } ?? [])
    }

    /// The first airport of each end is the main one; the rest get small dots.
    func setTicket(from: [Airport], to: [Airport]) {
        if origin?.code != from.first?.code { origin = from.first }
        if destination?.code != to.first?.code { destination = to.first }
        let fromRest = Array(from.dropFirst()), toRest = Array(to.dropFirst())
        if originAlso.map(\.code) != fromRest.map(\.code) { originAlso = fromRest }
        if destinationAlso.map(\.code) != toRest.map(\.code) { destinationAlso = toRest }
    }

    func show(_ flights: [Flight]?) {
        let ids = flights?.map(\.id)
        if focus?.map(\.id) != ids { focus = flights }
    }
}

extension EnvironmentValues {
    /// The map behind the current tab, if it has one.
    @Entry var mapStage: MapStage? = nil
}

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }

    init?(_ airport: Airport?) {
        guard let airport, let lat = airport.latitude, let lon = airport.longitude else { return nil }
        self.init(lon: lon, lat: lat)
    }

    /// Initial compass bearing to another point, in degrees from north.
    func bearing(to other: GeoPoint) -> Double {
        let p1 = lat * .pi / 180, p2 = other.lat * .pi / 180
        let dl = (other.lon - lon) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return atan2(y, x) * 180 / .pi
    }
}

// MARK: - Scene

/// One line on the map.
private struct MapLine: Identifiable {
    let id: String
    /// Dense great-circle points, origin first.
    var points: [GeoPoint]
    var color: Color
    var width: CGFloat
    var dashed: Bool
}

/// One dot on the map.
private struct MapDot: Identifiable {
    let id: String
    var point: GeoPoint
    var code: String
    var kind: Kind
    enum Kind { case origin, destination, stop, small }
}

/// Everything drawn for the current stage, plus how to frame it.
private struct MapScene {
    var lines: [MapLine] = []
    var dots: [MapDot] = []
    /// The line that animates in (draw + plane); nil for static scenes.
    var animatedLineID: String?
    var camera: MapCameraPosition = .automatic
    /// Changes whenever the scene meaningfully changes, to restart animations.
    var key = ""

    static func build(_ stage: MapStage) -> MapScene {
        var scene = MapScene()
        if let flights = stage.focus, let first = flights.first {
            let color = Livery.routeColor(for: first.primaryAirlineCode ?? first.legs.first?.airlineCode ?? "")
            let route = ChartRoute(flights: flights)
            if route.outbound.count > 1 {
                scene.lines.append(MapLine(id: "out", points: route.outbound, color: color, width: 3, dashed: false))
                scene.animatedLineID = "out"
            }
            if route.returning.count > 1 {
                scene.lines.append(MapLine(id: "back", points: route.returning, color: color.opacity(0.55), width: 2, dashed: true))
            }
            if let o = route.origin { scene.dots.append(MapDot(id: "o", point: o.point, code: o.code, kind: .origin)) }
            if let d = route.destination { scene.dots.append(MapDot(id: "d", point: d.point, code: d.code, kind: .destination)) }
            for (i, stop) in route.stops.enumerated() {
                scene.dots.append(MapDot(id: "s\(i)", point: stop, code: "", kind: .stop))
            }
            scene.camera = fit(route.outbound + route.returning)
            scene.key = "focus-" + flights.map(\.id).joined(separator: "|")
            return scene
        }

        switch stage.mode {
        case .search:
            let o = GeoPoint(stage.origin), d = GeoPoint(stage.destination)
            if let o, let origin = stage.origin {
                scene.dots.append(MapDot(id: "o", point: o, code: origin.code, kind: .origin))
            }
            let originArea = stage.originAlso.compactMap { a in GeoPoint(a).map { (a, $0) } }
            for (airport, point) in originArea {
                scene.dots.append(MapDot(id: "o-\(airport.code)", point: point, code: airport.code, kind: .small))
            }
            for airport in stage.destinationAlso where stage.destination != nil {
                if let point = GeoPoint(airport) {
                    scene.dots.append(MapDot(id: "d-\(airport.code)", point: point, code: airport.code, kind: .small))
                }
            }
            if let o, let d, let destination = stage.destination, o != d {
                let points = o.greatCircle(to: d, count: max(16, Int(o.angle(to: d) * 160)))
                scene.lines.append(MapLine(id: "out", points: points, color: Theme.accent, width: 3, dashed: false))
                scene.dots.append(MapDot(id: "d", point: d, code: destination.code, kind: .destination))
                scene.animatedLineID = "out"
                scene.camera = fit(points)
                scene.key = "route-\(stage.origin?.code ?? "")-\(destination.code)"
            } else if let o {
                // Home with two airports: frame both, else zoom in on the one.
                scene.camera = originArea.isEmpty
                    ? .camera(MapCamera(centerCoordinate: o.coordinate, distance: 90_000))
                    : fit([o] + originArea.map(\.1))
                scene.key = "origin-\(([stage.origin?.code ?? ""] + stage.originAlso.map(\.code)).joined(separator: "+"))"
            } else {
                scene.camera = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 39, longitude: -98), distance: 6_000_000))
                scene.key = "empty"
            }

        case .trips:
            var all: [GeoPoint] = []
            for trip in stage.allTrips {
                let route = ChartRoute(flights: trip.flights)
                guard route.outbound.count > 1 else { continue }
                let color: Color
                if trip.isPast {
                    color = Theme.secondary.opacity(0.35)
                } else if trip.isBooked {
                    color = Theme.accent
                } else {
                    color = Livery.routeColor(for: trip.mainAirline ?? "")
                }
                scene.lines.append(MapLine(id: trip.id.uuidString, points: route.outbound, color: color,
                                           width: trip.isPast ? 1.5 : 2.5, dashed: false))
                if let o = route.origin {
                    scene.dots.append(MapDot(id: "\(trip.id)-o", point: o.point, code: o.code, kind: .small))
                }
                if let d = route.destination {
                    scene.dots.append(MapDot(id: "\(trip.id)-d", point: d.point, code: d.code, kind: .small))
                }
                if !trip.isPast { all += route.outbound }
            }
            scene.camera = all.isEmpty ? .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 39, longitude: -98), distance: 6_000_000))
                : fit(all)
            scene.key = "trips-" + stage.allTrips.map(\.id.uuidString).joined()
        }
        return scene
    }

    /// Frames a whole route (or several) with room around it. MapKit fits
    /// the rect to the visible area above the panel, so a long east–west
    /// route still fits a narrow portrait screen. Points are unwrapped
    /// across the date line so Pacific routes stay in one piece.
    static func fit(_ points: [GeoPoint]) -> MapCameraPosition {
        guard let first = points.first else { return .automatic }

        // Long routes (SFO → SYD) are too big for a flat rect: MapKit stops
        // zooming out, so the route ends up edge to edge. Show them on the
        // globe instead, looking down on the middle of the route from far
        // enough away to see both ends.
        let sum = points.reduce(SIMD3<Double>(0, 0, 0)) { $0 + $1.unit }
        if (sum * sum).sum() > 1e-9 {
            let center = GeoPoint(unit: sum)
            let reach = points.map { center.angle(to: $0) }.max() ?? 0
            if reach > 0.3 {   // more than ~17° from the middle to an end
                let distance = min(34_000_000, reach * 6_371_000 * 4.6)
                return .camera(MapCamera(centerCoordinate: center.coordinate, distance: distance))
            }
        }

        let world = MKMapSize.world.width
        let x0 = MKMapPoint(first.coordinate).x
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for point in points {
            let mp = MKMapPoint(point.coordinate)
            var x = mp.x
            if x - x0 > world / 2 { x -= world } else if x0 - x > world / 2 { x += world }
            minX = min(minX, x); maxX = max(maxX, x)
            minY = min(minY, mp.y); maxY = max(maxY, mp.y)
        }
        // At least ~400 km across, so short hops aren't zoomed in too far.
        let minimum = MKMapPointsPerMeterAtLatitude(first.lat) * 400_000
        var rect = MKMapRect(x: minX, y: minY, width: max(maxX - minX, minimum), height: max(maxY - minY, minimum))
        // Generous room around the route: the end dots, their code labels,
        // the map button and the Apple Maps logo all need space.
        rect = rect.insetBy(dx: -rect.width * 0.35, dy: -rect.height * 0.5)
        return .rect(rect)
    }
}

// MARK: - Map

/// The Apple Maps map behind Search and Trips.
struct FlightMap: View {
    let stage: MapStage
    var satellite: Bool
    /// Space under the panel at the height routes are framed for (half
    /// height). New routes are fitted above it.
    var framingInset: CGFloat? = nil
    /// Space under the panel where it rests now. The Apple Maps logo and
    /// Legal link sit just above it, so they follow the panel.
    var panelInset: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mapFocusOffset) private var focusOffset
    @State private var position: MapCameraPosition = .automatic
    @State private var progress: Double = 1
    @State private var endShown = true
    @State private var animation: Task<Void, Never>?
    /// The bottom safe area the map has now (see `panelInset`).
    @State private var bottomInset: CGFloat?
    /// A new route is still flying in; the logo waits until it lands.
    @State private var framing = false
    @State private var landed: Task<Void, Never>?

    var body: some View {
        let scene = MapScene.build(stage)
        Map(position: $position, interactionModes: .all) {
            ForEach(scene.lines) { line in
                let visible = line.id == scene.animatedLineID ? partial(line.points) : line.points
                if visible.count > 1 {
                    MapPolyline(coordinates: visible.map(\.coordinate), contourStyle: .geodesic)
                        .stroke(line.color, style: StrokeStyle(lineWidth: line.width, lineCap: .round, lineJoin: .round,
                                                               dash: line.dashed ? [5, 6] : []))
                }
            }

            ForEach(scene.dots) { dot in
                if dot.kind != .destination || endShown || scene.animatedLineID == nil {
                    Annotation("", coordinate: dot.point.coordinate, anchor: .center) {
                        DotView(dot: dot)
                    }
                }
            }

            if let id = scene.animatedLineID, progress < 1,
               let line = scene.lines.first(where: { $0.id == id }), let pose = planePose(line.points) {
                Annotation("", coordinate: pose.point.coordinate, anchor: .center) {
                    Image(systemName: "airplane")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 3)
                        .rotationEffect(.degrees(pose.bearing - 90))
                }
            }
        }
        .mapStyle(satellite
                  ? MapStyle.imagery(elevation: .realistic)
                  : MapStyle.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .safeAreaPadding(.bottom, bottomInset ?? 0)
        // Once a fitted route lands, hold it as a plain camera. MapKit fits
        // a rect to the safe area, so changing the safe area (to move the
        // logo with the panel) would otherwise re-fit the route; a camera
        // ignores the safe area and stays put.
        .onMapCameraChange(frequency: .onEnd) { context in
            if position.rect != nil {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { position = .camera(context.camera) }
            }
            if framing { settle() }
        }
        .onChange(of: panelInset) {
            guard !framing else { return }   // applied when the route lands
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { bottomInset = panelInset }
        }
        .onAppear {
            bottomInset = framingInset ?? panelInset
            apply(scene, animated: false)
        }
        .onChange(of: scene.key) { apply(MapScene.build(stage), animated: true) }
        // The panel moved: re-aim, without replaying the route.
        .onChange(of: focusOffset) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) {
                position = aimed(MapScene.build(stage).camera)
            }
        }
    }

    /// MapKit centers a camera view in the map's full frame, ignoring the
    /// safe area, so a globe view or a lone origin sat behind the panel.
    /// Move the camera south so its target lands in the middle of the part
    /// you can see. Fitted rects already respect the safe area.
    private func aimed(_ position: MapCameraPosition) -> MapCameraPosition {
        guard let camera = position.camera, focusOffset != 0 else { return position }
        // MapKit's view is about 30° tall: half of it spans tan(15°) × distance.
        let meters = Double(focusOffset) * 2 * camera.distance * tan(.pi / 12)
        let degrees = meters / 6_371_000 * 180 / .pi
        var center = camera.centerCoordinate
        center.latitude = max(-80, min(80, center.latitude - degrees))
        return .camera(MapCamera(centerCoordinate: center, distance: camera.distance,
                                 heading: camera.heading, pitch: camera.pitch))
    }

    /// The route has landed: move the logo above the panel where it is now.
    private func settle() {
        framing = false
        landed?.cancel()
        guard let panelInset, panelInset != bottomInset else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { bottomInset = panelInset }
    }

    /// Moves the camera and replays the route drawing for a new scene.
    private func apply(_ scene: MapScene, animated: Bool) {
        animation?.cancel()
        // Fit the new route above a half-height panel, wherever the panel
        // is, like Flighty; the logo goes back above the panel once it lands.
        if let framingInset, framingInset != bottomInset {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { bottomInset = framingInset }
        }
        framing = true
        landed?.cancel()
        landed = Task { @MainActor in
            // In case MapKit reports no camera change (same view as before).
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled, framing else { return }
            settle()
        }
        withAnimation(animated && !reduceMotion ? .smooth(duration: 1.1) : nil) {
            position = aimed(scene.camera)
        }
        guard scene.animatedLineID != nil, animated, !reduceMotion else {
            progress = 1
            endShown = true
            return
        }
        progress = 0
        endShown = false
        animation = Task { @MainActor in
            // Let the camera settle a moment before drawing.
            try? await Task.sleep(for: .milliseconds(650))
            let steps = 60
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                progress = Double(step) / Double(steps)
                try? await Task.sleep(for: .milliseconds(24))
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { endShown = true }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            SoundFX.ding.play(volume: 0.5)
        }
    }

    private func partial(_ points: [GeoPoint]) -> [GeoPoint] {
        guard progress < 1, points.count > 1 else { return points }
        let end = max(1, Int(Double(points.count - 1) * progress))
        return Array(points.prefix(end + 1))
    }

    private func planePose(_ points: [GeoPoint]) -> (point: GeoPoint, bearing: Double)? {
        guard points.count > 1 else { return nil }
        let i = min(points.count - 2, max(0, Int(Double(points.count - 1) * progress)))
        return (points[i + 1], points[i].bearing(to: points[i + 1]))
    }
}

/// An airport dot with its code.
private struct DotView: View {
    let dot: MapDot
    @State private var shown = false

    var body: some View {
        Group {
            switch dot.kind {
            case .origin, .destination:
                VStack(spacing: 4) {
                    Circle()
                        .fill(Theme.background)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(dot.kind == .origin ? Color.white : Theme.accent, lineWidth: 3))
                    Text(dot.code)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(height: 18)
                        .background(Theme.background.opacity(0.85), in: Capsule())
                }
                .offset(y: 11)
            case .stop:
                Circle()
                    .fill(Theme.background)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            case .small:
                Circle()
                    .fill(.white)
                    .frame(width: 6, height: 6)
            }
        }
        .scaleEffect(shown ? 1 : 0.2)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { shown = true }
        }
    }
}
