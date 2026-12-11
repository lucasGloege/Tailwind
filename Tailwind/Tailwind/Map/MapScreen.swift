import SwiftUI

/// How tall the panel over the map is.
enum PanelDetent: CaseIterable {
    /// Mostly map: room for one question (Search's "Where to?").
    case low
    case medium
    /// Nearly full screen.
    case high
}

/// A full-screen map with a draggable panel on top (Flighty-style). On wide
/// screens held sideways (iPhone Duo open) the panel becomes a column on
/// the left.
struct MapScreen<Panel: View>: View {
    let stage: MapStage
    @ViewBuilder var panel: () -> Panel

    @Environment(UserPrefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var detent: PanelDetent

    init(stage: MapStage, initial: PanelDetent = .medium, @ViewBuilder panel: @escaping () -> Panel) {
        self.stage = stage
        self.panel = panel
        _detent = State(initialValue: initial)
    }


    var body: some View {
        GeometryReader { geo in
            if usesColumn(geo) {
                wide(geo)
            } else {
                compact(geo)
            }
        }
        // The keyboard (typing in the airport picker sheet) must not count:
        // it shrank the panel heights and the map's open space mid-search,
        // so the next route was framed for a squashed screen and came out
        // zoomed far in.
        .ignoresSafeArea(.keyboard)
        .environment(\.mapStage, stage)
    }

    /// The side column needs a wide screen that's wider than tall. iPhone
    /// Duo open reports a regular width both ways round, but held tall
    /// (669 x 951) a 400-point column left the map a sliver, so tall
    /// screens get the phone's bottom panel.
    private func usesColumn(_ geo: GeometryProxy) -> Bool {
        let width = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let height = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        return hSize == .regular && width >= 700 && width > height * 1.2
    }

    // MARK: Phone

    /// The panel's heights. Folded like a laptop (held tall, bent at the
    /// hinge), the half-height panel stops just below the fold, so the map
    /// gets the top half and the panel the bottom one.
    private func heights(_ geo: GeometryProxy) -> PanelHeights {
        guard let fold = geo.fold, fold.isBent, !fold.isVertical else {
            return PanelHeights(geo)
        }
        return PanelHeights(geo, medium: geo.size.height - fold.frame.maxY)
    }

    private func height(_ d: PanelDetent, in geo: GeometryProxy) -> CGFloat {
        heights(geo)(d)
    }

    private func compact(_ geo: GeometryProxy) -> some View {
        // The map fills the screen and never changes size or position:
        // resizing or sliding a live map while the panel animates starved
        // Metal of drawables (frozen, half-black map, and a Metal assert in
        // debug builds). Routes are framed above a half-height panel, through
        // rects shaped for that space (MapScene.shaped) and a focus offset (camera views:
        // long routes on the globe, a lone origin). Like Flighty, that framing
        // stays put when the panel moves: lower it and the route gets room
        // below, raise it and the panel slides over the map.
        let shift = height(.medium, in: geo) + geo.safeAreaInsets.bottom
        // The map's safe area ends at the low panel, so MapKit's logo and
        // Legal link sit just above the panel Search opens with (and tuck
        // under it when it's raised). Fitted routes are shaped to land above
        // the half-height panel anyway (MapScene.shaped).
        let lowInset = height(.low, in: geo) + geo.safeAreaInsets.bottom
        let screen = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        let focus = (shift - geo.safeAreaInsets.top) / 2 / max(screen, 1)
        return ZStack(alignment: .bottom) {
            Color.clear
                .overlay {
                    FlightMap(stage: stage, satellite: prefs.settings.mapSatellite)
                        .safeAreaPadding(.top, geo.safeAreaInsets.top)
                        .safeAreaPadding(.bottom, lowInset)
                        .environment(\.mapFocusOffset, focus)
                        .environment(\.mapViewport, compactViewport(geo, screen: screen, shift: shift, lowInset: lowInset))
                }
                .ignoresSafeArea()

            styleToggle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 16)
                .padding(.top, 8)
                .opacity(detent == .high ? 0 : 1)

            // The panel lives in its own view so dragging it re-renders
            // only the panel, never the map or this screen.
            PanelSheet(detent: $detent, heights: heights(geo),
                       content: panel().environment(\.horizontalSizeClass, .compact))
        }
    }

    private func compactViewport(_ geo: GeometryProxy, screen: CGFloat, shift: CGFloat, lowInset: CGFloat) -> MapViewport {
        let width = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let medium = screen - geo.safeAreaInsets.top - shift
        var viewport = MapViewport(width: width, mediumHeight: medium,
                                   lowHeight: screen - geo.safeAreaInsets.top - lowInset)
        // Long routes on the globe are fitted above the half-height panel
        // (FlightMap.globeFit). A fixed, phone-tuned distance put the route
        // behind the panel on the closed Duo turned sideways (it showed
        // Mexico) and ran its ends off the sides elsewhere.
        do {
            let screenOrigin = geo.frame(in: .global).origin
            let mapX = screenOrigin.x - geo.safeAreaInsets.leading, mapY = screenOrigin.y - geo.safeAreaInsets.top
            viewport.frame = CGSize(width: width, height: screen)
            viewport.safe = CGRect(x: mapX, y: mapY + geo.safeAreaInsets.top, width: width,
                                   height: screen - geo.safeAreaInsets.top - lowInset)
            viewport.visible = CGRect(x: screenOrigin.x, y: screenOrigin.y,
                                      width: geo.size.width, height: medium)
        }
        return viewport
    }

    // MARK: Wide (iPhone Duo open)

    private func wide(_ geo: GeometryProxy) -> some View {
        // Flat, the map fills the screen and the column is a panel on its
        // left you drag down like the phone's, for more map. Its safe area
        // starts right of the column, so routes are framed beside it and
        // stay put while the column moves (like the phone's panel).
        // Bent like a book, the column fills the page left of the fold and
        // the map the page right of it, neither running into the crease;
        // the column stays full height there.
        let fullWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let fold = geo.fold.flatMap { $0.isVertical ? $0 : nil }
        let column = columnWidth(geo, fold: fold)
        let bentAt = fold.flatMap { $0.isBent && column == $0.frame.minX - 12 ? $0.frame.maxX : nil }
        let mapStart = bentAt.map { geo.safeAreaInsets.leading + $0 } ?? 0
        let mapWidth = max(240, fullWidth - mapStart)
        let fullHeight = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        // The map's own padding: clear of the column, or of the crease.
        let leadingPad: CGFloat = bentAt == nil ? geo.safeAreaInsets.leading + 12 + column + 12 : 12
        // On screen (global coordinates), for MapViewport.
        let screenOrigin = geo.frame(in: .global).origin
        let mapVisible = CGRect(x: screenOrigin.x - geo.safeAreaInsets.leading + mapStart + leadingPad,
                                y: screenOrigin.y + 12,
                                width: mapWidth - leadingPad - geo.safeAreaInsets.trailing,
                                height: geo.size.height - 24)
        return ZStack(alignment: .bottomLeading) {
            Theme.background.ignoresSafeArea()

            Color.clear
                .overlay(alignment: .trailing) {
                    FlightMap(stage: stage, satellite: prefs.settings.mapSatellite)
                        .safeAreaPadding(.leading, leadingPad)
                        .safeAreaPadding(.trailing, geo.safeAreaInsets.trailing)
                        .safeAreaPadding(.vertical, 12)
                        .environment(\.mapViewport, MapViewport(
                            frame: CGSize(width: mapWidth, height: fullHeight),
                            safe: mapVisible,
                            visible: mapVisible,
                            above: bentAt == nil ? band(geo, over: heights(geo).medium) : .zero,
                            aboveLow: bentAt == nil ? band(geo, over: heights(geo).low) : .zero))
                        .frame(width: mapWidth)
                }
                .ignoresSafeArea()

            styleToggle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(16)

            if bentAt == nil {
                PanelSheet(detent: $detent, heights: heights(geo), content: columnContent())
                    .frame(width: column)
                    .padding(.leading, 12)
            } else {
                columnContent()
                    .environment(\.panelDetent, .high)
                    .frame(width: column)
                    .frame(maxHeight: .infinity)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.4), radius: 16)
                    .padding(12)
            }
        }
    }

    /// On screen, the map above the open Duo's column when it's `height`
    /// tall, from just under the screen's top edge (the clock sits in the
    /// corner, over the map).
    private func band(_ geo: GeometryProxy, over height: CGFloat) -> CGRect {
        let origin = geo.frame(in: .global).origin
        let top = origin.y - geo.safeAreaInsets.top + 8
        return CGRect(x: origin.x + 12, y: top,
                      width: geo.size.width - 24, height: origin.y + geo.size.height - height - 12 - top)
    }

    private func columnContent() -> some View {
        panel()
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.inMapColumn, true)
            // The sideways tab bar adds a trailing safe area that was
            // squeezing the column's content into its left two thirds.
            // This stops it at the column; the navigation stack inside
            // still inherits it from UIKit, which mapPanelContent() undoes.
            .ignoresSafeArea(.container, edges: .horizontal)
    }

    /// About 40% of the open screen: room for full city names on the ticket
    /// without crowding the map. It always ends before the fold, and
    /// reaches it when the screen is bent there.
    private func columnWidth(_ geo: GeometryProxy, fold: Fold?) -> CGFloat {
        let usual = min(520, max(400, geo.size.width * 0.4))
        guard let fold else { return usual }
        // The column starts 12 points in; the fold's frame already keeps
        // a margin either side of the crease.
        let toFold = fold.frame.minX - 12
        guard toFold >= 320 else { return usual }
        return fold.isBent ? toFold : min(usual, toFold)
    }

    // MARK: Map / Satellite

    private var styleToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) { prefs.settings.mapSatellite.toggle() }
        } label: {
            Image(systemName: prefs.settings.mapSatellite ? "map.fill" : "globe.americas.fill")
                // A soft blur crossfade between the two icons, on the icon
                // only: on the glass, it re-rendered the glass mid-swap.
                .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                // Interactive glass does its own press; a scaling button
                // style on top made the glass update twice a frame.
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(prefs.settings.mapSatellite ? "Show map" : "Show satellite")
        .sensoryFeedback(.selection, trigger: prefs.settings.mapSatellite)
    }
}

/// Lets a screen in the panel move it: Search drops to its low height for
/// "Where to?" and rises once there's a trip to show.
struct PanelRequest: Equatable {
    let move: (PanelDetent) -> Void
    func callAsFunction(_ detent: PanelDetent) { move(detent) }
    /// Always equal: the panel rebuilds this every frame of a drag, and a
    /// "changed" environment value re-rendered every screen reading it
    /// (all of Search) on each frame.
    static func == (lhs: PanelRequest, rhs: PanelRequest) -> Bool { true }
}

extension EnvironmentValues {
    /// How far above the map's middle the visible middle is, as a share of
    /// the map's height (the panel covers the bottom).
    @Entry var mapFocusOffset: CGFloat = 0
    /// The map's open space, for framing something above the low panel.
    @Entry var mapViewport = MapViewport()
    /// How tall the panel is right now (`.high` for the Duo column).
    @Entry var panelDetent: PanelDetent = .medium
    @Entry var requestPanelDetent = PanelRequest { _ in }
    /// Inside the side column of the wide layout (iPhone Duo open).
    @Entry var inMapColumn = false
}

extension View {
    /// For each screen of a navigation stack shown in a map panel. In the
    /// Duo's side column the stack inherits the sideways tab bar's trailing
    /// safe area from UIKit (about 84 points) even though the column ends
    /// far from it, which laid every screen out a quarter narrower than the
    /// column and truncated city names, times and flight details. Ignoring
    /// it lets the screens use the column's full width.
    func mapPanelContent() -> some View {
        modifier(MapPanelContent())
    }
}

private struct MapPanelContent: ViewModifier {
    @Environment(\.inMapColumn) private var inColumn

    func body(content: Content) -> some View {
        // Edges, not an if/else, so the screen keeps its identity (and
        // state) when the Duo folds or unfolds.
        content.ignoresSafeArea(.container, edges: inColumn ? .horizontal : [])
    }
}

// MARK: - Panel

/// The map's width and the height you can see above the panel: at the
/// half-height panel routes are framed for, and at the low panel (the
/// map's safe area, where the logo sits). Zero on the Duo layout.
struct MapViewport: Equatable {
    var width: CGFloat = 0
    var mediumHeight: CGFloat = 0
    var lowHeight: CGFloat = 0
    /// For globe views of long routes (FlightMap.globeFit): the map's size,
    /// and on screen (global coordinates) its safe area and the part of it
    /// you can see, which the route is fitted into.
    var frame: CGSize = .zero
    var safe: CGRect = .zero
    var visible: CGRect = .zero
    /// Other parts you can see, for a route MapKit won't zoom out far
    /// enough to fit in `visible`: on the open Duo, the band above the
    /// column at half height, then the taller one above it dragged down.
    var above: CGRect = .zero
    var aboveLow: CGRect = .zero
}

/// The panel's three resting heights for a screen size.
struct PanelHeights {
    let low: CGFloat, medium: CGFloat, high: CGFloat

    /// `medium` overrides the half-height default (iPhone Duo folded).
    init(_ geo: GeometryProxy, medium: CGFloat? = nil) {
        let full = geo.size.height
        low = 200
        self.medium = medium.map { min(full - 120, max(320, $0)) } ?? max(320, full * 0.5)
        high = full - 12
    }

    func callAsFunction(_ detent: PanelDetent) -> CGFloat {
        switch detent {
        case .low: low
        case .medium: medium
        case .high: high
        }
    }

    /// Past the top or bottom height the panel still follows your finger,
    /// but less and less, then springs back when you let go.
    func rubberBanded(_ raw: CGFloat) -> CGFloat {
        func stretch(_ over: CGFloat) -> CGFloat { over * 0.55 * 240 / (240 + over * 0.55) }
        if raw > high { return high + stretch(raw - high) }
        if raw < low { return low - stretch(low - raw) }
        return raw
    }

    func nearest(to height: CGFloat) -> PanelDetent {
        PanelDetent.allCases.min { abs(self($0) - height) < abs(self($1) - height) } ?? .medium
    }
}

/// The panel's settle: the feel it always had (response 0.38, damping
/// 0.86), now able to start at a velocity.
private let panelSpring = Spring(response: 0.38, dampingRatio: 0.86)

/// The draggable sheet. It keeps its resting size while you drag and only
/// slides; it resizes once, instantly, when it settles (or is moved by a
/// tap or a screen asking), keeping its top edge in place, then springs
/// the rest of the way. Resizing the content on every frame is what made
/// it feel heavy.
///
/// The spring is run here rather than by SwiftUI, so it can start at the
/// speed your finger let go at (a flick carries on instead of hitting a
/// wall), and so grabbing the panel mid-glide stops it right where it is
/// instead of letting it keep sliding under your finger.
private struct PanelSheet<Content: View>: View {
    @Binding var detent: PanelDetent
    let heights: PanelHeights
    let content: Content

    @GestureState private var drag: CGFloat = 0
    /// A pull handed over by the content's scroll view (pulled down at
    /// its top), in points.
    @State private var pulled: CGFloat = 0
    /// The content is taller than the panel (it can scroll at full height).
    @State private var contentScrolls = true
    /// Leftover slide after a resize while it's held still (caught by a
    /// finger mid-glide).
    @State private var held: CGFloat = 0
    /// Leftover slide springing back to 0.
    @State private var glide: Glide?
    /// When the finger last moved, so a drag that pauses before letting go
    /// isn't flung by the speed it had before the pause.
    @State private var lastMove: (y: CGFloat, time: Date) = (0, .distantPast)

    private let handleHeight: CGFloat = 22

    private struct Glide: Equatable {
        let id = UUID()
        /// Slide left to go, in points (positive: the panel is still below
        /// where it's headed).
        let from: CGFloat
        /// Points per second, positive downward.
        let velocity: CGFloat
        let start: Date

        func value(at date: Date) -> CGFloat {
            let t = max(0, date.timeIntervalSince(start))
            return CGFloat(panelSpring.value(fromValue: Double(from), toValue: 0,
                                             initialVelocity: Double(velocity), time: t))
        }

        func speed(at date: Date) -> CGFloat {
            let t = max(0, date.timeIntervalSince(start))
            return CGFloat(panelSpring.velocity(fromValue: Double(from), toValue: 0,
                                                initialVelocity: Double(velocity), time: t))
        }
    }

    private func settle(at date: Date) -> CGFloat {
        glide?.value(at: date) ?? held
    }

    var body: some View {
        TimelineView(.animation(paused: glide == nil)) { context in
            sheet(settle: settle(at: context.date))
        }
        .sensoryFeedback(.selection, trigger: detent)
    }

    private func sheet(settle: CGFloat) -> some View {
        let base = heights(detent)
        let current = heights.rubberBanded(base - drag - pulled)
        return VStack(spacing: 0) {
            handle
                .gesture(dragGesture, including: panelOwnsContent ? .subviews : .all)
            content
                // Below full height, a swipe on the content moves the panel
                // (like Apple Maps); at full height it scrolls, and only if
                // there's more than fits. Pulling down at the top hands the
                // drag back to the panel (panelScrollHandoff).
                .scrollDisabled(detent != .high)
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
                // Laid out at full height, with the part below the visible
                // edge as safe area, so a drag reveals buttons and rows that
                // are already there instead of an empty panel.
                .safeAreaPadding(.bottom, heights.high - base)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.panelDetent, detent)
                .environment(\.requestPanelDetent, PanelRequest { move(to: $0) })
                .environment(\.panelHandoff, PanelHandoff(
                    changed: { catchGlide(); pulled = $0 },
                    ended: { translation, velocity in
                        let base = heights(detent)
                        let next = heights.nearest(to: base - translation - velocity * 0.2)
                        move(to: next, from: heights.rubberBanded(base - translation) - held,
                             velocity: velocity, clearPull: true)
                    },
                    scrolls: { contentScrolls = $0 }))
        }
        .frame(height: heights.high, alignment: .top)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .background {
            // Runs well below the panel, so lifting it never shows a gap.
            UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                .fill(Theme.background)
                .padding(.bottom, -heights.high)
        }
        // A soft edge drawn as a gradient strip: a real shadow on a shape
        // this size had to be re-rendered offscreen every frame it moved.
        .overlay(alignment: .top) {
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                .frame(height: 24)
                .offset(y: -24)
                .allowsHitTesting(false)
        }
        .offset(y: heights.high - current + settle)
        // Below full height (or when nothing scrolls) the whole panel drags;
        // otherwise only the handle does and the content scrolls.
        // High priority: once a finger moves, the drag wins and the button
        // under it (like "From") doesn't fire on release.
        .highPriorityGesture(dragGesture, including: panelOwnsContent ? .all : .subviews)
    }

    /// Whether a drag anywhere on the panel moves it: below full height, or
    /// at full height when there's nothing to scroll.
    private var panelOwnsContent: Bool { detent != .high || !contentScrolls }

    /// A finger took the panel mid-glide: hold it where it is right now.
    private func catchGlide() {
        guard let glide else { return }
        held = glide.value(at: .now)
        self.glide = nil
    }

    /// Resize to `next` instantly with the top edge where it is now, then
    /// spring the slide home, starting at `velocity` (points per second,
    /// positive downward: the finger's speed when it let go). A tap or a
    /// screen asking mid-glide keeps the speed it's already moving at.
    private func move(to next: PanelDetent, from shown: CGFloat? = nil, velocity: CGFloat? = nil,
                      clearPull: Bool = false) {
        let now = Date.now
        let from = shown ?? (heights(detent) - settle(at: now))
        let velocity = velocity ?? glide?.speed(at: now) ?? 0
        guard next != detent || from != heights(next) || clearPull else { return }
        // A hard flick past the top or bottom is mostly absorbed by the
        // rubber band; don't fling the panel off with it.
        let speed = max(-4000, min(4000, velocity))
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            detent = next
            held = 0
            if clearPull { pulled = 0 }
            let leftover = heights(next) - from
            if abs(leftover) < 0.5 && abs(speed) < 1 {
                glide = nil
            } else {
                let started = Glide(from: leftover, velocity: speed, start: now)
                glide = started
                endGlide(started)
            }
        }
    }

    /// Stops the timeline once the spring has come to rest.
    private func endGlide(_ started: Glide) {
        // Until it's within a quarter point of rest.
        let duration = panelSpring.settlingDuration(fromValue: Double(started.from), toValue: 0,
                                                    initialVelocity: Double(started.velocity),
                                                    epsilon: 0.25) + 0.05
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            if glide == started { glide = nil }
        }
    }

    private var dragGesture: some Gesture {
        // Global coordinates: the panel moves under the finger, so local
        // ones shift every frame and made the drag jitter.
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($drag) { value, state, _ in
                // Sideways swipes (chips, carousels) don't move the panel.
                let t = value.translation
                state = abs(t.height) >= abs(t.width) ? t.height : 0
            }
            .onChanged { value in
                catchGlide()
                if abs(value.translation.height - lastMove.y) > 0.5 {
                    lastMove = (value.translation.height, value.time)
                }
            }
            .onEnded { value in
                let t = value.translation
                guard abs(t.height) >= abs(t.width) else {
                    // A sideways swipe that caught the panel: let it finish.
                    if held != 0 { move(to: detent) }
                    return
                }
                let base = heights(detent)
                // Held still for a moment before letting go: no fling. The
                // gesture keeps reporting the speed from before the pause.
                let paused = value.time.timeIntervalSince(lastMove.time) > 0.05
                lastMove = (0, .distantPast)
                // Snap to the nearest height, nudged by how fast it was flicked.
                let aim = paused ? t.height : value.predictedEndTranslation.height
                let next = heights.nearest(to: base - aim)
                move(to: next, from: heights.rubberBanded(base - t.height) - held,
                     velocity: paused ? 0 : value.velocity.height)
            }
    }

    private var handle: some View {
        Capsule()
            .fill(Theme.raised)
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: handleHeight)
            .contentShape(Rectangle())
            .onTapGesture { move(to: detent == .high ? .medium : .high) }
            .accessibilityElement()
            .accessibilityLabel("Panel")
            .accessibilityHint("Swipe up or down to resize")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(to: detent == .low ? .medium : .high)
                case .decrement: move(to: detent == .high ? .medium : .low)
                @unknown default: break
                }
            }
    }
}
