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
        attach()
        reportScrolls()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attach()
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

    /// The vertical scroll view under this probe: walk up a few levels and
    /// look for one whose frame covers us.
    private func findScrollView() -> UIScrollView? {
        var ancestor = superview
        for _ in 0..<8 {
            guard let level = ancestor else { return nil }
            let mine = level.convert(bounds, from: self)
            if let hit = search(level, covering: mine) { return hit }
            ancestor = level.superview
        }
        return nil
    }

    private func search(_ root: UIView, covering rect: CGRect, depth: Int = 0) -> UIScrollView? {
        guard depth < 8 else { return nil }
        for child in root.subviews where child !== self {
            if let sv = child as? UIScrollView, sv.frame.intersects(rect), sv.bounds.height > 120 {
                return sv
            }
            if let deeper = search(child, covering: child.convert(rect, from: root), depth: depth + 1) {
                return deeper
            }
        }
        return nil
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
