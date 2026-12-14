import FlightKit
import SwiftUI

/// First-launch setup: welcome → home airports → airlines → tolerance → Ask Tailwind.
struct OnboardingView: View {
    @Environment(UserPrefs.self) private var prefs
    var onFinish: () -> Void

    @State private var step = 0
    /// The wordmark grows with the reader's text size.
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = 40
    private let lastStep = 4

    var body: some View {
        // On iPhone Duo open, each step reads like a spread: what it asks on
        // the left page, where you answer on the right one.
        FoldPages {
            spreadLeft
        } trailing: {
            spreadRight
        } single: {
            singleColumn
        }
        .animation(Theme.spring, value: step)
        .screenBackground()
        .sensoryFeedback(.impact(weight: .light), trigger: step)
    }

    private var singleColumn: some View {
        VStack(spacing: 0) {
            if step > 0 {
                progress
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
            }

            Group {
                if step == 0 {
                    welcome
                } else {
                    page(title: title, subtitle: subtitle) { control }
                }
            }
            .id(step)
            .transition(stepTransition)

            bottomBar
        }
        .readableWidth(760)
    }

    // MARK: Two pages (iPhone Duo open)

    private var spreadLeft: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step > 0 {
                progress.padding(.top, 12)
            }
            Group {
                if step == 0 {
                    VStack(spacing: 20) {
                        Image(systemName: "airplane.departure")
                            .font(.system(size: 60, weight: .medium))
                            .foregroundStyle(.tint)
                        Text("Tailwind")
                            .font(.system(size: wordmarkSize, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(title).font(.largeTitle.weight(.semibold))
                        Text(subtitle).font(.title3).foregroundStyle(.secondary)
                    }
                    .padding(.top, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .id(step)
            .transition(.opacity)
            // The same height as the right page's buttons, so both pages
            // center on the same line.
            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                        .foregroundStyle(.secondary)
                }
                Spacer()
                forwardButtons.hidden()
            }
            .padding(.vertical, 16)
        }
        .padding(.horizontal, 24)
    }

    private var spreadRight: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if step == 0 {
                    Text("The cheapest way there.\nThe flights you actually want.")
                        .font(.title3)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    // Lines up with the title, below the progress bar.
                    VStack(alignment: .leading, spacing: 0) { control }
                        .padding(.top, 44)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .id(step)
            .transition(stepTransition)
            HStack {
                Spacer()
                forwardButtons
            }
            .padding(.vertical, 16)
        }
        .padding(.horizontal, 24)
    }

    // MARK: Pieces

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private var title: String {
        switch step {
        case 1: "Where do you fly from?"
        case 2: "Your airlines"
        case 3: "Worth a little extra?"
        default: "Meet Ask Tailwind"
        }
    }

    private var subtitle: String {
        switch step {
        case 1: "Pick your home airports. The first one fills in \"From\" automatically."
        case 2: "Tap them in the order you like them. When the price is close, they float to the top."
        case 3: "How much more would you pay to fly your airlines instead of the cheapest option?"
        default: "Plan a trip by just saying it: \"4 days in Raleigh in January.\" Ask searches real prices and saves the one you pick."
        }
    }

    /// Where you answer the step.
    @ViewBuilder
    private var control: some View {
        switch step {
        case 1:
            HomeAirportsPicker()
        case 2:
            AirlinePickerGrid()
        case 3:
            ToleranceEditor().padding(.top, 24)
            Spacer()
        default:
            AskOnboardingStep()
            Spacer()
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "airplane.departure")
                .font(.system(size: 60, weight: .medium))
                .foregroundStyle(.tint)
            Text("Tailwind")
                .font(.system(size: wordmarkSize, weight: .semibold))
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
            Text(title).font(.title.weight(.semibold))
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
            forwardButtons
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    /// Skip (where a step can be skipped) and Continue.
    @ViewBuilder
    private var forwardButtons: some View {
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

    private var buttonTitle: String {
        switch step {
        case 0: return "Get started"
        case 1: return prefs.settings.homeAirports.isEmpty ? "Continue" : "Continue (\(prefs.settings.homeAirports.count))"
        case 2: return prefs.settings.favoriteAirlines.isEmpty ? "Continue" : "Continue (\(prefs.settings.favoriteAirlines.count))"
        case 3: return "Continue"
        default: return "Start searching"
        }
    }
}

/// The Ask Tailwind step: on or off, and what it needs.
private struct AskOnboardingStep: View {
    @Environment(UserPrefs.self) private var prefs

    var body: some View {
        @Bindable var bindable = prefs
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $bindable.settings.askEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Use Ask Tailwind").font(.headline)
                    Text("Adds an Ask tab. You can change this in Settings.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .tint(Theme.accent)
            .padding(Theme.cardPadding)
            .card()

            VStack(alignment: .leading, spacing: 10) {
                Label("Runs on Apple Intelligence, on your iPhone", systemImage: "sparkles")
                Label("Needs Apple Intelligence turned on: Settings → Apple Intelligence & Siri", systemImage: "gearshape")
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)

            if prefs.settings.askEnabled, let reason = AskAI.unavailableReason {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.warning)
                    Text(reason).font(.footnote)
                }
                .padding(Theme.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
    }
}
