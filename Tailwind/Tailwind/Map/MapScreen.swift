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
/// screens (iPhone Duo open) the panel becomes a column on the left.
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
    @GestureState private var drag: CGFloat = 0

    private let handleHeight: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            if hSize == .regular {
                wide(geo)
            } else {
                compact(geo)
            }
        }
        .environment(\.mapStage, stage)
        .environment(\.panelDetent, hSize == .regular ? .high : detent)
        .environment(\.requestPanelDetent, PanelRequest { new in
            guard hSize != .regular, new != detent else { return }
            detent = new
        })
    }

    // MARK: Phone

    private func height(_ d: PanelDetent, in geo: GeometryProxy) -> CGFloat {
        let full = geo.size.height
        switch d {
        case .low: return 200
        case .medium: return max(320, full * 0.5)
        case .high: return full - 12
        }
    }

    private func compact(_ geo: GeometryProxy) -> some View {
        let base = height(detent, in: geo)
        let current = rubberBanded(base - drag, in: geo)
        // The map is taller than the screen by the panel's height and slid
        // up by the same amount, so its middle is the middle of the part you
        // can see. That centers the globe camera (long routes), which MapKit
        // places in the map's frame and not its safe area. The safe area
        // trims the frame to the visible part for fitted rects (short
        // routes) and keeps the Apple Maps logo above the panel.
        // It follows the panel's resting height, not the live drag: resizing
        // the map on every frame made it jitter. Its bottom edge always
        // reaches the screen's, so nothing opens up while you drag.
        // Its size never changes, only where it sits: resizing a map while
        // it animates makes Metal drop frames ("Failed to acquire drawable").
        let shift = min(base, height(.medium, in: geo)) + geo.safeAreaInsets.bottom
        let maxShift = height(.medium, in: geo) + geo.safeAreaInsets.bottom
        let screen = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        let mapHeight = screen + maxShift
        let offset = -(shift + maxShift) / 2
        return ZStack(alignment: .bottom) {
            Color.clear
                .overlay(alignment: .top) {
                    FlightMap(stage: stage, satellite: prefs.settings.mapSatellite)
                        .safeAreaPadding(.top, geo.safeAreaInsets.top - offset)
                        .safeAreaPadding(.bottom, (shift + maxShift) / 2)
                        .frame(height: mapHeight)
                        .offset(y: offset)
                        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: shift)
                }
                .ignoresSafeArea()

            styleToggle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, 16)
                .padding(.top, 8)
                .opacity(detent == .high ? 0 : 1)

            VStack(spacing: 0) {
                handle
                    .gesture(dragGesture(geo))
                panel()
                    .environment(\.horizontalSizeClass, .compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: current, alignment: .top)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
            .background {
                // Runs down behind the tab bar to the bottom of the screen.
                UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                    .fill(Theme.background)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: detent)
        }
        .sensoryFeedback(.selection, trigger: detent)
    }

    private var handle: some View {
        Capsule()
            .fill(Theme.raised)
            .frame(width: 38, height: 5)
            .frame(maxWidth: .infinity)
            .frame(height: handleHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation { detent = detent == .high ? .medium : .high }
            }
            .accessibilityElement()
            .accessibilityLabel("Panel")
            .accessibilityHint("Swipe up or down to resize")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: detent = detent == .low ? .medium : .high
                case .decrement: detent = detent == .high ? .medium : .low
                @unknown default: break
                }
            }
    }

    /// Past the top or bottom height the panel still follows your finger,
    /// but less and less, then springs back when you let go.
    private func rubberBanded(_ raw: CGFloat, in geo: GeometryProxy) -> CGFloat {
        let lo = height(.low, in: geo), hi = height(.high, in: geo)
        func stretch(_ over: CGFloat) -> CGFloat { over * 0.55 * 240 / (240 + over * 0.55) }
        if raw > hi { return hi + stretch(raw - hi) }
        if raw < lo { return lo - stretch(lo - raw) }
        return raw
    }

    private func dragGesture(_ geo: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($drag) { value, state, _ in state = value.translation.height }
            .onEnded { value in
                // Snap to the nearest height, nudged by how fast it was flicked.
                let projected = height(detent, in: geo) - value.predictedEndTranslation.height
                detent = PanelDetent.allCases.min { abs(height($0, in: geo) - projected) < abs(height($1, in: geo) - projected) } ?? .medium
            }
    }

    // MARK: Wide (iPhone Duo open)

    private func wide(_ geo: GeometryProxy) -> some View {
        // The map starts just behind the column's right edge (instead of
        // filling the screen with a padded safe area) so the globe camera,
        // which MapKit centers in the map's frame, lands in the open space.
        let fullWidth = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
        let column = columnWidth(geo)
        let mapStart = geo.safeAreaInsets.leading + 12 + column - 40
        return ZStack(alignment: .leading) {
            Theme.background.ignoresSafeArea()

            Color.clear
                .overlay(alignment: .trailing) {
                    FlightMap(stage: stage, satellite: prefs.settings.mapSatellite)
                        .safeAreaPadding(.leading, 52)
                        .safeAreaPadding(.trailing, geo.safeAreaInsets.trailing)
                        .safeAreaPadding(.vertical, 12)
                        .frame(width: max(240, fullWidth - mapStart))
                }
                .ignoresSafeArea()

            styleToggle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(16)

            panel()
                .environment(\.horizontalSizeClass, .compact)
                // The sideways tab bar adds a trailing safe area that was
                // squeezing the column's content into its left two thirds.
                .ignoresSafeArea(.container, edges: .horizontal)
                .frame(width: column)
                .frame(maxHeight: .infinity)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 16)
                .padding(12)
        }
    }

    /// About 40% of the open screen: room for full city names on the ticket
    /// without crowding the map.
    private func columnWidth(_ geo: GeometryProxy) -> CGFloat {
        min(520, max(400, geo.size.width * 0.4))
    }

    // MARK: Map / Satellite

    private var styleToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) { prefs.settings.mapSatellite.toggle() }
        } label: {
            Image(systemName: prefs.settings.mapSatellite ? "map.fill" : "globe.americas.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .glassEffect(.regular, in: Circle())
                // A soft blur crossfade between the two icons.
                .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .accessibilityLabel(prefs.settings.mapSatellite ? "Show map" : "Show satellite")
        .sensoryFeedback(.selection, trigger: prefs.settings.mapSatellite)
    }
}

/// Lets a screen in the panel move it: Search drops to its low height for
/// "Where to?" and rises once there's a trip to show.
struct PanelRequest {
    let move: (PanelDetent) -> Void
    func callAsFunction(_ detent: PanelDetent) { move(detent) }
}

extension EnvironmentValues {
    /// How tall the panel is right now (`.high` for the Duo column).
    @Entry var panelDetent: PanelDetent = .medium
    @Entry var requestPanelDetent = PanelRequest { _ in }
}
