import FlightKit
import SwiftUI

/// First-launch setup: welcome → home airports → airlines → tolerance.
struct OnboardingView: View {
    @Environment(UserPrefs.self) private var prefs
    var onFinish: () -> Void

    @State private var step = 0
    private let lastStep = 3

    var body: some View {
        VStack(spacing: 0) {
            if step > 0 {
                progress
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
            }

            Group {
                switch step {
                case 0: welcome
                case 1: page(title: "Where do you fly from?",
                             subtitle: "Pick your home airports. The first one fills in \"From\" automatically.") {
                        HomeAirportsPicker()
                    }
                case 2: page(title: "Your airlines",
                             subtitle: "Tap them in the order you like them. When the price is close, they float to the top.") {
                        AirlinePickerGrid()
                    }
                default: page(title: "Worth a little extra?",
                              subtitle: "How much more would you pay to fly your airlines instead of the cheapest option?") {
                        ToleranceEditor().padding(.top, 24)
                        Spacer()
                    }
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            ))

            bottomBar
        }
        .animation(Theme.spring, value: step)
        .readableWidth(760)
        .screenBackground()
        .sensoryFeedback(.impact(weight: .light), trigger: step)
    }

    // MARK: Pieces

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "airplane.departure")
                .font(.system(size: 60, weight: .medium))
                .foregroundStyle(.tint)
            Text("Tailwind")
                .font(.system(size: 40, weight: .semibold))
            Text("The cheapest way there.\nThe flights you actually want.")
                .font(.title3)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func page<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 28, weight: .semibold))
            Text(subtitle).foregroundStyle(.secondary)
            content().padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(1...lastStep, id: \.self) { i in
                Capsule()
                    .fill(i <= step ? Theme.accent : Theme.raised)
                    .frame(height: 4)
            }
        }
    }

    private var bottomBar: some View {
        HStack {
            if step > 0 {
                Button("Back") { step -= 1 }
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if step == 1 || step == 2 {
                Button("Skip") { step += 1 }
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 12)
            }
            Button {
                if step < lastStep { step += 1 } else { onFinish() }
            } label: {
                Text(buttonTitle)
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .contentTransition(.numericText())
            }
            .buttonStyle(PrimaryButtonStyle())
            .fixedSize()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var buttonTitle: String {
        switch step {
        case 0: return "Get started"
        case 1: return prefs.settings.homeAirports.isEmpty ? "Continue" : "Continue (\(prefs.settings.homeAirports.count))"
        case 2: return prefs.settings.favoriteAirlines.isEmpty ? "Continue" : "Continue (\(prefs.settings.favoriteAirlines.count))"
        default: return "Start searching"
        }
    }
}
