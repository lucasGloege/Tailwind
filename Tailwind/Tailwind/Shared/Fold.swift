import SwiftUI

// MARK: - The fold (iPhone Duo)

/// Where a folding screen (iPhone Duo open) folds, in a geometry proxy's
/// coordinates.
struct Fold {
    /// The crease plus the margin iOS keeps either side of it.
    let frame: CGRect
    /// Bent at the fold right now (half open), not lying flat.
    let isBent: Bool

    /// Held sideways, the fold runs top to bottom between a left and a
    /// right page.
    var isVertical: Bool { frame.height > frame.width }
}

extension GeometryProxy {
    /// The fold, from iOS 27.1, flat or bent. Nil on screens that don't
    /// fold, on the Duo's outer screen, and before 27.1.
    var fold: Fold? {
        guard #available(iOS 27.1, *),
              let region = reservedRegions(kind: .division, options: .includeInactive).first
        else { return nil }
        return Fold(frame: region.frame, isBent: region.isActive)
    }

    /// The two pages either side of a fold running top to bottom, when
    /// each is at least `minWidth` wide. Nil otherwise (phones, the Duo
    /// closed or held tall, a sheet that doesn't reach the fold).
    func pages(minWidth: CGFloat = 300) -> (leading: CGFloat, gap: CGFloat, trailing: CGFloat)? {
        guard let fold, fold.isVertical else { return nil }
        let leading = fold.frame.minX
        let trailing = size.width - fold.frame.maxX
        guard leading >= minWidth, trailing >= minWidth else { return nil }
        return (leading, fold.frame.width, trailing)
    }
}

/// Two views on the two pages of a folding screen held open sideways, each
/// ending at the fold so nothing sits in the crease. Anywhere else, the
/// one-column `single` view instead.
struct FoldPages<Leading: View, Trailing: View, Single: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var single: Single

    var body: some View {
        GeometryReader { geo in
            if let pages = geo.pages() {
                HStack(spacing: 0) {
                    leading.frame(width: pages.leading)
                    Spacer(minLength: pages.gap)
                    trailing.frame(width: pages.trailing)
                }
            } else {
                single
            }
        }
    }
}

// MARK: - Readable width

extension View {
    /// Caps content at a readable width and centers it; no effect on
    /// regular iPhones. On iPhone Duo open, content that would sit across
    /// the fold moves onto the left page instead.
    func readableWidth(_ width: CGFloat = Theme.readableWidth) -> some View {
        modifier(ReadableWidth(width: width))
    }
}

private struct ReadableWidth: ViewModifier {
    let width: CGFloat
    /// The left page's width, when centered content would cross the fold.
    @State private var page: CGFloat?

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: page ?? width)
            .frame(maxWidth: .infinity, alignment: page == nil ? .center : .leading)
            .onGeometryChange(for: CGFloat?.self) { geo in
                // Full-width content (width .infinity) is laid out on
                // purpose; leave it be.
                guard width.isFinite, let pages = geo.pages() else { return nil }
                let shown = min(width, geo.size.width)
                let start = (geo.size.width - shown) / 2
                let crosses = start < pages.leading + pages.gap && start + shown > pages.leading
                return crosses ? pages.leading : nil
            } action: { page = $0 }
    }
}
