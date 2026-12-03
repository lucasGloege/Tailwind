import SwiftUI
import UIKit

/// Lets the panel take over when you pull down on its content while the
/// content is scrolled to the top (like Apple Maps' sheets): the list stops,
/// the panel follows your finger, and letting go snaps it like a drag.
struct PanelHandoff: Equatable {
    /// Always equal, so rebuilding it each frame doesn't re-render readers.
    static func == (lhs: PanelHandoff, rhs: PanelHandoff) -> Bool { true }

    var changed: (CGFloat) -> Void = { _ in }
    var ended: (_ translation: CGFloat, _ velocity: CGFloat) -> Void = { _, _ in }
    /// Whether the content is taller than the panel. If not, dragging it at
    /// full height moves the panel instead.
    var scrolls: (Bool) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var panelHandoff = PanelHandoff()
}

extension View {
    /// Put on a panel screen's vertical ScrollView.
    func panelScrollHandoff() -> some View {
        overlay(alignment: .top) {
            PanelScrollHandoff()
                .frame(height: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct PanelScrollHandoff: UIViewRepresentable {
    @Environment(\.panelHandoff) private var handoff

    func makeUIView(context: Context) -> HandoffProbe {
        let probe = HandoffProbe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: HandoffProbe, context: Context) {
        probe.handoff = handoff
    }
}

/// An invisible view that finds the scroll view it sits on and listens to
/// its pan gesture.
final class HandoffProbe: UIView {
    var handoff = PanelHandoff()
    private weak var scrollView: UIScrollView?
    private var sizeWatch: NSKeyValueObservation?
    private var boundsWatch: NSKeyValueObservation?
    private var following = false
    private var anchor: CGFloat = 0

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Back on screen (popped back to): tell the panel again.
        lastScrolls = nil
        if window == nil { detach() }
        attach()
        reportScrolls()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attach()
    }

    private func detach() {
        scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(pan(_:)))
        scrollView = nil
        sizeWatch = nil
        boundsWatch = nil
    }

    private func attach() {
        guard scrollView == nil, window != nil, let found = findScrollView() else { return }
        scrollView = found
        found.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        sizeWatch = found.observe(\.contentSize) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.reportScrolls() }
        }
        boundsWatch = found.observe(\.bounds) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.reportScrolls() }
        }
        reportScrolls()
    }

    private var lastScrolls: Bool?

    private func reportScrolls() {
        guard let sv = scrollView else { return }
        let visible = sv.bounds.height - sv.adjustedContentInset.top - sv.adjustedContentInset.bottom
        let scrolls = sv.contentSize.height > visible + 1
        guard scrolls != lastScrolls else { return }
        lastScrolls = scrolls
        handoff.scrolls(scrolls)
    }

    /// The vertical scroll view this probe sits on: the probe is laid over
    /// the top of its screen's ScrollView, so it's the scroll view that
    /// lines up with it on screen. Walking up and taking the first one that
    /// merely overlapped sometimes caught the screen behind in a navigation
    /// stack (the Saved or Results list under a trip): when that list was
    /// short, the panel thought nothing scrolled and took every swipe.
    private func findScrollView() -> UIScrollView? {
        guard let window else { return nil }
        let mine = convert(bounds, to: window)
        var ancestor = superview
        for _ in 0..<8 {
            guard let level = ancestor else { return nil }
            var best: (view: UIScrollView, gap: CGFloat)?
            collect(level, in: window, matching: mine, best: &best)
            if let best { return best.view }
            ancestor = level.superview
        }
        return nil
    }

    private func collect(_ root: UIView, in window: UIWindow, matching mine: CGRect,
                         best: inout (view: UIScrollView, gap: CGFloat)?, depth: Int = 0) {
        guard depth < 8 else { return }
        for child in root.subviews where child !== self && !child.isHidden && child.alpha > 0.01 {
            if let sv = child as? UIScrollView, sv.bounds.height > 120 {
                let frame = sv.convert(sv.bounds, to: window)
                // Same column, and the probe's top inside it.
                let lined = abs(frame.minX - mine.minX) < 2 && abs(frame.width - mine.width) < 2
                    && mine.minY >= frame.minY - 2 && mine.minY <= frame.maxY
                if lined {
                    let gap = abs(frame.minY - mine.minY)
                    if best == nil || gap < best!.gap { best = (sv, gap) }
                    continue   // its own subviews are its content
                }
            }
            collect(child, in: window, matching: mine, best: &best, depth: depth + 1)
        }
    }

    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard let sv = scrollView else { return }
        let top = -sv.adjustedContentInset.top
        let y = gesture.translation(in: sv.superview).y
        switch gesture.state {
        case .began:
            following = false
        case .changed:
            // At the top and pulling down: the panel takes over from here.
            // (Short content: the panel's own drag already has it.)
            if !following, y > 0, lastScrolls == true, sv.contentOffset.y <= top + 0.5 {
                following = true
                anchor = y
            }
            if following {
                sv.contentOffset.y = top
                handoff.changed(max(0, y - anchor))
            }
        case .ended, .cancelled, .failed:
            if following {
                handoff.ended(max(0, y - anchor), gesture.velocity(in: sv.superview).y)
            }
            following = false
        default:
            break
        }
    }
}
