import FlightKit
import SwiftUI
import UIKit

// MARK: - Geometry

/// A point on Earth in degrees.
struct GeoPoint: Hashable {
    var lon: Double
    var lat: Double

    init(lon: Double, lat: Double) {
        self.lon = lon
        self.lat = lat
    }

    init?(airport code: String) {
        guard let a = Directory.airport(code), let lat = a.latitude, let lon = a.longitude else { return nil }
        self.init(lon: lon, lat: lat)
    }

    fileprivate var unit: SIMD3<Double> {
        let l = lon * .pi / 180, p = lat * .pi / 180
        return SIMD3(cos(p) * cos(l), cos(p) * sin(l), sin(p))
    }

    fileprivate init(unit v: SIMD3<Double>) {
        let n = v / (v * v).sum().squareRoot()
        self.init(lon: atan2(n.y, n.x) * 180 / .pi, lat: asin(max(-1, min(1, n.z))) * 180 / .pi)
    }

    /// Central angle to another point, in radians.
    func angle(to other: GeoPoint) -> Double {
        let d = (unit * other.unit).sum()
        return acos(max(-1, min(1, d)))
    }

    /// Great-circle distance in statute miles.
    func miles(to other: GeoPoint) -> Double { angle(to: other) * 3958.8 }

    /// `count + 1` points along the great circle to `other`.
    func greatCircle(to other: GeoPoint, count: Int = 96) -> [GeoPoint] {
        let a = unit, b = other.unit
        let omega = angle(to: other)
        guard omega > 1e-6 else { return [self, other] }
        return (0...count).map { i in
            let t = Double(i) / Double(count)
            let s1 = sin((1 - t) * omega) / sin(omega)
            let s2 = sin(t * omega) / sin(omega)
            return GeoPoint(unit: a * s1 + b * s2)
        }
    }
}

/// Orthographic ("globe") projection centered on one point.
struct GlobeProjection {
    var center: GeoPoint
    var radius: CGFloat
    var origin: CGPoint

    private var sinP0: Double { sin(center.lat * .pi / 180) }
    private var cosP0: Double { cos(center.lat * .pi / 180) }

    /// Projects a point. Points on the far side are pulled onto the globe's
    /// edge, which keeps land that crosses the horizon in one piece.
    func project(_ p: GeoPoint) -> (point: CGPoint, visible: Bool) {
        let l = (p.lon - center.lon) * .pi / 180
        let phi = p.lat * .pi / 180
        let cosc = sinP0 * sin(phi) + cosP0 * cos(phi) * cos(l)
        var x = cos(phi) * sin(l)
        var y = cosP0 * sin(phi) - sinP0 * cos(phi) * cos(l)
        if cosc < 0 {
            let len = max(1e-9, (x * x + y * y).squareRoot())
            x /= len
            y /= len
        }
        return (CGPoint(x: origin.x + radius * x, y: origin.y - radius * y), cosc >= 0)
    }
}

/// The world's coastlines, bundled (Natural Earth 1:110m, public domain).
enum WorldLand {
    static let rings: [[GeoPoint]] = {
        guard let url = Bundle.main.url(forResource: "land", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([[[Double]]].self, from: data) else { return [] }
        return raw.map { ring in ring.compactMap { $0.count == 2 ? GeoPoint(lon: $0[0], lat: $0[1]) : nil } }
    }()
}

// MARK: - Route model

/// What the map draws: the outbound legs (solid) and return legs (dashed).
struct ChartRoute: Equatable {
    var outbound: [GeoPoint]
    var returning: [GeoPoint]
    var stops: [GeoPoint]
    var origin: (code: String, city: String, point: GeoPoint)?
    var destination: (code: String, city: String, point: GeoPoint)?

    static func == (a: ChartRoute, b: ChartRoute) -> Bool {
        a.outbound == b.outbound && a.returning == b.returning
    }

    init(flights: [Flight]) {
        func path(_ flight: Flight?) -> (line: [GeoPoint], stops: [GeoPoint]) {
            guard let flight else { return ([], []) }
            var codes = [flight.legs.first?.departureAirport ?? flight.origin ?? ""]
            codes += flight.legs.map(\.arrivalAirport)
            let points = codes.compactMap { GeoPoint(airport: $0) }
            var line: [GeoPoint] = []
            for (a, b) in zip(points, points.dropFirst()) {
                let seg = a.greatCircle(to: b, count: max(8, Int(a.angle(to: b) * 120)))
                line += line.isEmpty ? seg : Array(seg.dropFirst())
            }
            return (line, Array(points.dropFirst().dropLast()))
        }
        let out = path(flights.first)
        let back: (line: [GeoPoint], stops: [GeoPoint]) = flights.count > 1 ? path(flights.last) : (line: [], stops: [])
        outbound = out.line
        returning = back.line
        stops = out.stops + back.stops

        if let code = flights.first?.origin, let p = GeoPoint(airport: code) {
            origin = (code, Directory.airport(code)?.city ?? code, p)
        }
        if let code = flights.first?.destination, let p = GeoPoint(airport: code) {
            destination = (code, Directory.airport(code)?.city ?? code, p)
        }
    }

    var isEmpty: Bool { outbound.count < 2 }

    /// Great-circle miles between the endpoints.
    var miles: Double? {
        guard let o = origin?.point, let d = destination?.point else { return nil }
        return o.miles(to: d)
    }
}

// MARK: - View

/// A dark chart of the trip: our own globe (no Apple Maps), the route drawn
/// as a great-circle arc in the airline's color, and a plane flying along it.
struct ChartMap: View {
    let route: ChartRoute
    var color: Color = Theme.accent
    /// Space at the bottom of the frame covered by other content (the sheet).
    var bottomInset: CGFloat = 0
    var topInset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 0
    @State private var chipsShown = false

    var body: some View {
        GeometryReader { geo in
            let layout = Layout(route: route, size: geo.size, top: topInset, bottom: bottomInset)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in layout.drawGlobe(in: ctx) }

                if !route.isEmpty {
                    if layout.returnPath.isEmpty == false {
                        PathShape(path: layout.returnPath)
                            .stroke(color.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 5]))
                            .opacity(drawn >= 1 ? 1 : 0)
                    }
                    PathShape(path: layout.outboundPath)
                        .stroke(color.opacity(0.2), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    PathShape(path: layout.outboundPath)
                        .trim(from: 0, to: drawn)
                        .stroke(color, style: StrokeStyle(lineWidth: 2.25, lineCap: .round))

                    ForEach(Array(layout.stopPoints.enumerated()), id: \.offset) { _, p in
                        Circle().fill(Theme.background).frame(width: 7, height: 7)
                            .overlay(Circle().strokeBorder(color, lineWidth: 1.5))
                            .position(p)
                    }
                    endpointDot(layout.start)
                    endpointDot(layout.end)

                    if drawn >= 1, !reduceMotion {
                        TimelineView(.animation) { timeline in
                            let t = timeline.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 9) / 9
                            let pose = layout.pose(at: t)
                            Image(systemName: "airplane")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .rotationEffect(.radians(pose.heading))
                                .position(pose.point)
                        }
                    }

                    if let o = route.origin {
                        chip(city: o.city, code: o.code, at: layout.start, size: geo.size)
                            .scaleEffect(chipsShown ? 1 : 0.4)
                            .opacity(chipsShown ? 1 : 0)
                    }
                    if let d = route.destination {
                        chip(city: d.city, code: d.code, at: layout.end, size: geo.size)
                            .scaleEffect(drawn >= 1 ? 1 : 0.4)
                            .opacity(drawn >= 1 ? 1 : 0)
                            .animation(.spring(response: 0.4, dampingFraction: 0.65), value: drawn)
                    }
                    if let miles = route.miles {
                        Text("\(Int(miles.rounded()).formatted()) mi")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.secondary)
                            .position(x: layout.apex.x, y: max(topInset + 8, layout.apex.y - 18))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color(hex: 0x050507))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .onAppear(perform: animateIn)
        .onChange(of: route) { drawn = 0; chipsShown = false; animateIn() }
    }

    private var accessibilityText: String {
        guard let o = route.origin, let d = route.destination else { return "Route map" }
        return "Route map, \(o.city) to \(d.city)"
    }

    private func animateIn() {
        if reduceMotion {
            drawn = 1
            chipsShown = true
            return
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.65).delay(0.15)) { chipsShown = true }
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 1.6).delay(0.3)) { drawn = 1 }
    }

    private func endpointDot(_ p: CGPoint) -> some View {
        Circle().fill(Color(hex: 0x050507)).frame(width: 10, height: 10)
            .overlay(Circle().strokeBorder(color, lineWidth: 2))
            .position(p)
    }

    private func chip(city: String, code: String, at p: CGPoint, size: CGSize) -> some View {
        HStack(spacing: 0) {
            Text(city)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(Theme.card)
            Text(code)
                .fontWeight(.semibold)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background(color)
                .foregroundStyle(Theme.background)
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .fixedSize()
        // Hang the chip below its dot, kept inside the frame.
        .alignmentGuide(.leading) { d in
            let x = min(max(p.x - d.width / 2, 8), size.width - d.width - 8)
            return -x
        }
        .alignmentGuide(.top) { _ in -(p.y + 12) }
    }

    // MARK: Layout

    private struct Layout {
        let projection: GlobeProjection
        let outboundPath: Path
        let returnPath: Path
        let outboundPoints: [CGPoint]
        let stopPoints: [CGPoint]
        let start: CGPoint
        let end: CGPoint
        let apex: CGPoint

        init(route: ChartRoute, size: CGSize, top: CGFloat, bottom: CGFloat) {
            let line = route.outbound
            let mid = line.isEmpty ? GeoPoint(lon: -100, lat: 40) : line[line.count / 2]
            let span = line.count > 1 ? line[0].angle(to: line[line.count - 1]) * 180 / .pi : 0
            // Center a little south of the route's middle so long routes bow
            // into an arc, like on a globe; short routes stay almost flat.
            let tilt = min(28, span * 0.3)
            let center = GeoPoint(lon: mid.lon, lat: max(-80, min(80, mid.lat - tilt)))

            // Fit the route into the visible area.
            let unit = GlobeProjection(center: center, radius: 1, origin: .zero)
            let pts = (line + route.returning).map { unit.project($0).point }
            let minX = pts.map(\.x).min() ?? -0.3, maxX = pts.map(\.x).max() ?? 0.3
            let minY = pts.map(\.y).min() ?? -0.3, maxY = pts.map(\.y).max() ?? 0.3
            let box = CGRect(x: 44, y: top + 64, width: max(40, size.width - 88), height: max(40, size.height - top - bottom - 128))
            let w = max(maxX - minX, 0.01), h = max(maxY - minY, 0.01)
            let radius = min(box.width / w, box.height / h, size.width * 40)
            let origin = CGPoint(x: box.midX - radius * (minX + maxX) / 2, y: box.midY - radius * (minY + maxY) / 2)
            let proj = GlobeProjection(center: center, radius: radius, origin: origin)
            projection = proj
            let outPts = line.map { proj.project($0).point }
            outboundPoints = outPts
            outboundPath = Path { p in if let f = outPts.first { p.move(to: f); p.addLines(outPts) } }
            let backPts = route.returning.map { proj.project($0).point }
            returnPath = Path { p in if let f = backPts.first { p.move(to: f); p.addLines(backPts) } }
            stopPoints = route.stops.map { proj.project($0).point }
            start = outPts.first ?? .zero
            end = outPts.last ?? .zero
            apex = outPts.min(by: { $0.y < $1.y }) ?? .zero
        }

        /// Position and heading at `t` (0...1) along the outbound path.
        func pose(at t: Double) -> (point: CGPoint, heading: Double) {
            let pts = outboundPoints
            guard pts.count > 1 else { return (pts.first ?? .zero, 0) }
            let f = t * Double(pts.count - 1)
            let i = min(Int(f), pts.count - 2)
            let r = f - Double(i)
            let a = pts[i], b = pts[i + 1]
            let p = CGPoint(x: a.x + (b.x - a.x) * r, y: a.y + (b.y - a.y) * r)
            // SF Symbol "airplane" points right.
            return (p, atan2(b.y - a.y, b.x - a.x))
        }

        func drawGlobe(in ctx: GraphicsContext) {
            let r = projection.radius, o = projection.origin
            let disc = Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2))
            ctx.fill(disc, with: .radialGradient(
                Gradient(colors: [Color(hex: 0x11151C), Color(hex: 0x090B10)]),
                center: CGPoint(x: o.x, y: o.y - r * 0.1), startRadius: 0, endRadius: r * 1.2))

            var clipped = ctx
            clipped.clip(to: disc)

            // Graticule every 15°.
            var grid = Path()
            for lon in stride(from: -180.0, to: 180.0, by: 15) {
                addLine(&grid, (stride(from: -80.0, through: 80.0, by: 2).map { GeoPoint(lon: lon, lat: $0) }))
            }
            for lat in stride(from: -75.0, through: 75.0, by: 15) {
                addLine(&grid, (stride(from: -180.0, through: 180.0, by: 2).map { GeoPoint(lon: $0, lat: lat) }))
            }
            clipped.stroke(grid, with: .color(.white.opacity(0.055)), lineWidth: 0.7)

            // Land.
            var land = Path()
            for ring in WorldLand.rings {
                let projected = ring.map { projection.project($0) }
                guard projected.contains(where: { $0.visible }), let first = projected.first else { continue }
                land.move(to: first.point)
                for p in projected.dropFirst() { land.addLine(to: p.point) }
                land.closeSubpath()
            }
            clipped.fill(land, with: .color(Color(hex: 0x1B1E25)), style: FillStyle(eoFill: true))
            clipped.stroke(land, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 0.6, lineJoin: .round))

            ctx.stroke(disc, with: .color(.white.opacity(0.1)), lineWidth: 1)
        }

        /// Adds only the visible stretches of a line.
        private func addLine(_ path: inout Path, _ points: [GeoPoint]) {
            var drawing = false
            for p in points {
                let pr = projection.project(p)
                if pr.visible {
                    if drawing { path.addLine(to: pr.point) } else { path.move(to: pr.point); drawing = true }
                } else {
                    drawing = false
                }
            }
        }
    }
}

/// Wraps a precomputed path so it can be trimmed and animated.
private struct PathShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path { path }
}

extension Livery {
    /// The airline's color, lifted so it reads as a line on the dark chart.
    static func routeColor(for code: String) -> Color {
        let ui = UIColor(accent(for: code))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        guard lum < 0.38 else { return Color(ui) }
        let mix = min(0.6, (0.38 - lum) * 1.6 + 0.2)
        return Color(red: r + (1 - r) * mix, green: g + (1 - g) * mix, blue: b + (1 - b) * mix)
    }
}
