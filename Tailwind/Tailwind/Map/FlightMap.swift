import CoreLocation
import FlightKit
import MapKit
import SwiftUI
import UIKit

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

    /// Everything the map draws from, as one string: the scene is only
    /// rebuilt when this changes, not every time the map re-renders.
    var signature: String {
        var parts = ["\(mode)"]
        parts.append((focus ?? []).map(\.id).joined(separator: "|"))
        parts.append(([origin] + originAlso).compactMap { $0?.code }.joined(separator: "+"))
        parts.append(([destination] + destinationAlso).compactMap { $0?.code }.joined(separator: "+"))
        if mode == .trips {
            parts.append(allTrips.map { trip in
                "\(trip.id)\(trip.isPast ? "p" : "")\(trip.isBooked ? "b" : "")\(trip.mainAirline ?? "")"
                    + trip.flights.map(\.id).joined()
            }.joined(separator: ","))
        }
        return parts.joined(separator: "/")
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

/// The last scene built, kept until the stage changes. Building one makes
/// every great circle (all saved trips on Trips), and the map re-renders
/// on every frame of the route animation and whenever the panel settles.
@MainActor
private final class SceneCache {
    private var signature: String?
    private var cached = MapScene()

    func scene(for stage: MapStage) -> MapScene {
        let current = stage.signature
        if current != signature {
            signature = current
            cached = MapScene.build(stage)
        }
        return cached
    }
}

/// The animated route while it's being drawn: its points on screen and
/// how far along each one is, so the line and plane can be drawn by
/// SwiftUI over the map. Redrawing a growing MapPolyline every frame was
/// too much for MapKit: the plane flew and the line only showed at the end.
private struct RouteDraw {
    let points: [CGPoint]
    let color: Color
    let width: CGFloat
    /// Distance along the line to each point.
    private let lengths: [CGFloat]

    init?(points: [CGPoint], color: Color, width: CGFloat) {
        guard points.count > 1 else { return nil }
        self.points = points
        self.color = color
        self.width = width
        var total: CGFloat = 0
        var lengths: [CGFloat] = [0]
        for i in 1..<points.count {
            total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
            lengths.append(total)
        }
        self.lengths = lengths
    }

    /// The line drawn up to `t` (0…1 of its length), the point there, and
    /// the heading there (radians, screen space).
    func at(_ t: CGFloat) -> (path: Path, point: CGPoint, angle: Double) {
        let total = lengths.last ?? 0
        let target = min(max(t, 0), 1) * total
        var i = 1
        while i < points.count - 1 && lengths[i] < target { i += 1 }
        let a = points[i - 1], b = points[i]
        let span = max(lengths[i] - lengths[i - 1], 0.0001)
        let f = min(max((target - lengths[i - 1]) / span, 0), 1)
        let point = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
        var path = Path()
        path.move(to: points[0])
        for p in points[1..<i] { path.addLine(to: p) }
        path.addLine(to: point)
        return (path, point, atan2(Double(b.y - a.y), Double(b.x - a.x)))
    }
}

/// The line and the plane, drawn over the map. Animatable: SwiftUI eases
/// `progress` itself, on every screen frame, with no map updates at all.
private struct RouteDrawing: View, Animatable {
    let draw: RouteDraw
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let now = draw.at(progress)
        ZStack(alignment: .topLeading) {
            now.path.stroke(draw.color, style: StrokeStyle(lineWidth: draw.width, lineCap: .round, lineJoin: .round))
            Image(systemName: "airplane")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 3)
                .rotationEffect(.radians(now.angle))
                .position(now.point)
                .opacity(progress < 0.995 ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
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
    /// Just your home airports (Search, before a destination): framed above
    /// the low panel Search opens with, close in, instead of above a
    /// half-height panel from far out.
    var restsLow: [GeoPoint]?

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
                scene.restsLow = [o] + originArea.map(\.1)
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

    /// Your home airports, close in: at least ~60 km across with room
    /// around, so SFO + SJC fill about half the width.
    static func homeRect(_ points: [GeoPoint]) -> MKMapRect? {
        guard let first = points.first else { return nil }
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for point in points {
            let mp = MKMapPoint(point.coordinate)
            minX = min(minX, mp.x); maxX = max(maxX, mp.x)
            minY = min(minY, mp.y); maxY = max(maxY, mp.y)
        }
        let minimum = MKMapPointsPerMeterAtLatitude(first.lat) * 60_000
        let w = max(maxX - minX, minimum) * 1.7
        let h = max(maxY - minY, minimum) * 1.7
        return MKMapRect(x: (minX + maxX) / 2 - w / 2, y: (minY + maxY) / 2 - h / 2, width: w, height: h)
    }

    /// The rect to hand MapKit so `target` lands centered in the top
    /// `visible` points of the map. MapKit fits a rect to its safe area
    /// (above the low panel, fixed: changing it resizes the live map), so
    /// this rect has exactly that area's shape, scaled for the target, and
    /// starts at its top.
    static func shaped(_ target: MKMapRect, into visible: CGFloat, in v: MapViewport) -> MKMapRect? {
        guard v.width > 0, v.lowHeight > 0, visible > 0 else { return nil }
        let width = Double(v.width), height = Double(visible)
        let scale = max(target.width / width, target.height / height)   // map points per screen point
        let top = target.midY - height * scale / 2
        return MKMapRect(x: target.midX - width * scale / 2, y: top,
                         width: width * scale, height: Double(v.lowHeight) * scale)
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
        // Room around the route for the end dots and their code labels
        // (it was 35% / 50% a side: "hella zoomed out").
        rect = rect.insetBy(dx: -rect.width * 0.18, dy: -rect.height * 0.3)
        return .rect(rect)
    }
}

// MARK: - Map

/// The Apple Maps map behind Search and Trips.
struct FlightMap: View {
    let stage: MapStage
    var satellite: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mapFocusOffset) private var focusOffset
    @Environment(\.mapViewport) private var viewport
    @State private var position: MapCameraPosition = .automatic
    /// The animated line is on the map (not still being drawn over it).
    @State private var lineShown = true
    @State private var endShown = true
    /// The route being drawn over the map, and how far along it is.
    @State private var draw: RouteDraw?
    @State private var drawProgress: CGFloat = 0
    /// Waiting for the camera to land before drawing.
    @State private var drawPending = false
    @State private var drawFallback: Task<Void, Never>?
    /// Which drawing is running, and since when (a stale completion or the
    /// camera's last update right as drawing starts must not end it).
    @State private var drawID = UUID()
    @State private var drawStarted = Date.distantPast
    @State private var cache = SceneCache()

    var body: some View {
        let scene = cache.scene(for: stage)
        MapReader { proxy in
        Map(position: $position, interactionModes: .all) {
            ForEach(scene.lines) { line in
                if line.id != scene.animatedLineID || lineShown {
                    MapPolyline(coordinates: line.points.map(\.coordinate), contourStyle: .geodesic)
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

        }
        .mapStyle(satellite
                  ? MapStyle.imagery(elevation: .realistic)
                  : MapStyle.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .overlay {
            if let draw {
                RouteDrawing(draw: draw, progress: drawProgress)
            }
        }
        // The camera landed: draw the route now, while the map holds still.
        // Moved by hand mid-draw: finish at once (the drawing is in screen
        // space and wouldn't follow).
        .onMapCameraChange(frequency: .onEnd) {
            if drawPending { startDraw(cache.scene(for: stage), proxy: proxy) }
        }
        .onMapCameraChange(frequency: .continuous) {
            if draw != nil, !lineShown, Date().timeIntervalSince(drawStarted) > 0.2 { finishDraw() }
        }
        .onAppear { apply(scene, animated: false, proxy: proxy) }
        .onDisappear { finishDraw(quietly: true) }
        .onChange(of: scene.key) { apply(cache.scene(for: stage), animated: true, proxy: proxy) }
        // The panel moved: re-aim, without replaying the route.
        // The Duo's map changed shape (folded, unfolded, turned): re-fit.
        .onChange(of: viewport) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) {
                position = framed(cache.scene(for: stage))
            }
        }
        .onChange(of: focusOffset) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) {
                position = framed(cache.scene(for: stage))
            }
        }
        }
    }

    /// Where the camera goes for a scene.
    private func framed(_ scene: MapScene) -> MapCameraPosition {
        // Home airports: above the low panel Search opens with.
        if let points = scene.restsLow, let home = MapScene.homeRect(points),
           let rect = MapScene.shaped(home, into: viewport.lowHeight, in: viewport) {
            return .rect(rect)
        }
        // Routes: above the half-height panel.
        if let target = scene.camera.rect,
           let rect = MapScene.shaped(target, into: viewport.mediumHeight, in: viewport) {
            return .rect(rect)
        }
        if let globe = globeFit(scene) {
            return globe
        }
        return aimed(scene.camera)
    }

    /// On iPhone Duo, a long route's globe view is fitted to the part of the
    /// map you can see: the fixed distance in MapScene.fit is tuned for a
    /// phone, and left SFO → JFK running off both sides of the Duo's map
    /// (under the column and the tab bar). This works out how far away the
    /// camera has to be for every point to land inside, with a margin, and
    /// shifts it so the route centers in that part. Nil elsewhere.
    private func globeFit(_ scene: MapScene) -> MapCameraPosition? {
        let frame = viewport.frame, visible = viewport.visible
        guard frame.height > 0, visible.width > 0, visible.height > 0,
              scene.camera.camera != nil else { return nil }
        let points = scene.lines.flatMap(\.points) + scene.dots.map(\.point)
        let sum = points.reduce(SIMD3<Double>(0, 0, 0)) { $0 + $1.unit }
        guard points.count > 1, (sum * sum).sum() > 1e-9 else { return nil }
        let center = GeoPoint(unit: sum)
        // Only the globe views of long routes (see MapScene.fit), not a
        // lone origin.
        guard (points.map { center.angle(to: $0) }.max() ?? 0) > 0.3 else { return nil }

        // Looking straight down on `center` from `d` meters up, a point
        // `x` meters east of it (in the plane the camera faces) lands
        // f · x / (d + R(1 − cos a)) points from the middle, where MapKit's
        // view is about 30° tall: f = half the frame's height / tan(15°).
        let radius = 6_371_000.0
        let f = Double(frame.height) / 2 / tan(.pi / 12)
        let c = center.unit
        let east = SIMD3<Double>(-sin(center.lon * .pi / 180), cos(center.lon * .pi / 180), 0)
        let north = SIMD3<Double>(-sin(center.lat * .pi / 180) * cos(center.lon * .pi / 180),
                                  -sin(center.lat * .pi / 180) * sin(center.lon * .pi / 180),
                                  cos(center.lat * .pi / 180))
        let halfWidth = Double(visible.width) / 2 * 0.7
        let halfHeight = Double(visible.height) / 2 * 0.7
        var distance = 1_000_000.0
        for point in points {
            let v = point.unit
            let x = abs((v * east).sum()) * radius
            let y = abs((v * north).sum()) * radius
            let sag = radius * (1 - (v * c).sum())
            distance = max(distance, x * f / halfWidth - sag, y * f / halfHeight - sag)
        }
        distance = min(34_000_000, distance)

        // MapKit centers the camera in the map's safe area: move it so the
        // route lands in the middle of the visible part instead.
        let metersPerPoint = distance / f
        let safe = viewport.safe
        let dx = Double(visible.midX - safe.midX), dy = Double(visible.midY - safe.midY)
        let moved = c + (east * (-dx) + north * dy) * metersPerPoint / radius
        return .camera(MapCamera(centerCoordinate: GeoPoint(unit: moved).coordinate, distance: distance))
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

    /// Moves the camera and replays the route drawing for a new scene.
    private func apply(_ scene: MapScene, animated: Bool, proxy: MapProxy) {
        finishDraw(quietly: true)
        guard scene.animatedLineID != nil, animated, !reduceMotion else {
            withAnimation(animated && !reduceMotion ? .smooth(duration: 1.1) : nil) {
                position = framed(scene)
            }
            lineShown = true
            endShown = true
            return
        }
        // A new route plays in three beats, one after another: the picker
        // closes and the panel settles at half height, then the camera
        // moves to show both ends, then the line draws. All at once, the
        // drawing was nearly over before you could see it.
        lineShown = false
        endShown = false
        drawFallback = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            drawPending = true
            withAnimation(.smooth(duration: 1.0)) {
                position = framed(cache.scene(for: stage))
            }
            // The draw starts when the camera lands (onMapCameraChange);
            // this is in case MapKit reports no change (already there).
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled, drawPending else { return }
            startDraw(cache.scene(for: stage), proxy: proxy)
        }
    }

    /// Draws the line and flies the plane over the map, then hands the line
    /// to the map and drops in the destination.
    private func startDraw(_ scene: MapScene, proxy: MapProxy) {
        drawPending = false
        drawFallback?.cancel()
        guard let lineID = scene.animatedLineID, let line = scene.lines.first(where: { $0.id == lineID }) else {
            finishDraw(quietly: true)
            return
        }
        let points = line.points.compactMap { proxy.convert($0.coordinate, to: .local) }
        guard let route = RouteDraw(points: points, color: line.color, width: line.width) else {
            finishDraw()
            return
        }
        let id = UUID()
        drawID = id
        drawStarted = Date()
        draw = route
        drawProgress = 0
        // Slow out, quick across, slow in, like a plane leaving and landing.
        withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 1.6)) {
            drawProgress = 1
        } completion: {
            if drawID == id, draw != nil, !lineShown { finishDraw() }
        }
    }

    /// The line goes onto the map and the destination drops in.
    private func finishDraw(quietly: Bool = false) {
        drawPending = false
        drawFallback?.cancel()
        let wasDrawing = draw != nil
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { lineShown = true }
        if wasDrawing && !quietly {
            // Keep the drawn line a moment while MapKit draws its own under
            // it, so there's no blink at the handoff.
            let id = drawID
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                guard drawID == id else { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { draw = nil; drawProgress = 0 }
            }
        } else {
            withTransaction(instant) { draw = nil; drawProgress = 0 }
        }
        if quietly {
            endShown = true
            return
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { endShown = true }
        if wasDrawing {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            SoundFX.ding.play(volume: 0.5)
        }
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
