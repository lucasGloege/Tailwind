import SwiftUI
import UIKit

/// The app icons you can pick. Each alternate lives in the asset catalog as
/// `AppIcon-<name>`, with a small `IconPreview-<name>` image for this screen.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case tailwind = "Tailwind"
    case sunset = "Sunset"
    case paper = "Paper"
    case board = "Board"
    case chart = "Chart"
    case wedge = "Wedge"
    case sweep = "Sweep"
    case mono = "Mono"
    case cabin = "Cabin"

    var id: String { rawValue }

    /// nil = the primary icon.
    var alternateName: String? { self == .tailwind ? nil : "AppIcon-\(rawValue)" }
    var preview: String { "IconPreview-\(rawValue)" }

    var title: String { self == .chart ? "Night chart" : rawValue }

    var blurb: String {
        switch self {
        case .tailwind: "The original. Plane on a sunset swoosh"
        case .sunset: "All orange, all the time"
        case .paper: "Off-white, like the boarding pass"
        case .board: "Split-flap letters from the departure board"
        case .chart: "Your route on the night chart"
        case .wedge: "A livery wedge in sunset orange"
        case .sweep: "A teal livery sweep"
        case .mono: "Quiet and gray for a minimal home screen"
        case .cabin: "Window seat at golden hour"
        }
    }

    static var current: AppIconChoice {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.alternateName == name } ?? .tailwind
    }
}

struct AppIconPicker: View {
    @State private var selected = AppIconChoice.current
    @State private var wiggle = 0
    @State private var failed = false

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 20) {
                    Image(selected.preview)
                        .resizable()
                        .frame(width: 112, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                        .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                        .keyframeAnimator(initialValue: 0.0, trigger: wiggle) { content, angle in
                            content.rotationEffect(.degrees(angle))
                        } keyframes: { _ in
                            KeyframeTrack(\.self) {
                                CubicKeyframe(-4, duration: 0.1)
                                CubicKeyframe(3, duration: 0.12)
                                CubicKeyframe(-2, duration: 0.12)
                                CubicKeyframe(0, duration: 0.12)
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(selected.title).font(.title3.weight(.semibold))
                        Text(selected.blurb)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 20)

                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(AppIconChoice.allCases) { choice in
                        Button { pick(choice) } label: {
                            VStack(spacing: 8) {
                                Image(choice.preview)
                                    .resizable()
                                    .frame(width: 76, height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                                    .padding(3)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(choice == selected ? Theme.accent : Theme.hairline,
                                                          lineWidth: choice == selected ? 2 : 1)
                                    }
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .foregroundStyle(Theme.background, Theme.accent)
                                            .scaleEffect(choice == selected ? 1 : 0.01)
                                            .opacity(choice == selected ? 1 : 0)
                                            .offset(x: 4, y: 4)
                                    }
                                Text(choice.title)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(choice == selected ? Color.primary : Theme.secondary)
                            }
                        }
                        .buttonStyle(PressableStyle(scale: 0.92))
                        .accessibilityLabel("\(choice.title) icon")
                        .accessibilityAddTraits(choice == selected ? .isSelected : [])
                    }
                }

                Text(failed ? "Couldn't change the icon. Try again." : "iOS shows a quick confirmation when the icon changes")
                    .font(.caption)
                    .foregroundStyle(failed ? Theme.warning : Theme.tertiary)
                    .frame(maxWidth: .infinity)
            }
            .padding(Theme.screenPadding)
            .readableWidth()
        }
        .screenBackground()
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func pick(_ choice: AppIconChoice) {
        guard choice != selected else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.65)) { selected = choice }
        wiggle += 1
        failed = false
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateName)
            } catch {
                failed = true
                selected = AppIconChoice.current
            }
        }
    }
}
