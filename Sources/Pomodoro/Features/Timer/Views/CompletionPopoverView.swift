import SwiftUI

struct CompletionPopoverView: View {
    @ObservedObject var model: TimerModel
    let ambient: AmbientPose
    let taskPointerRegions: TaskPointerRegions
    @FocusState private var isPrimaryButtonFocused: Bool
    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }
    private var offer: CompletionOffer { model.completionOffer }
    private var offerMode: IdleMode { IdleMode(phase: offer.phase) }
    private var modeColors: ModeColors { palette.modeColors(for: offer.phase) }
    private var accent: Color { modeColors.accent }

    private var bodyText: String {
        if model.isEditingTask { return model.taskEditingHint }
        switch model.phase {
        case .focus:
            return L10n.count("completion.body.focus_done", Int(model.snapshot.totalSeconds / 60))
        case .shortBreak:
            return L10n.string("completion.body.break_ready")
        case .longBreak:
            return L10n.string("completion.body.long_break_ready")
        }
    }

    private var actionTitle: String {
        L10n.string("timer.action.start")
    }

    private var actionHint: String {
        offerMode.startHint
    }

    var body: some View {
        VStack(spacing: 0) {
            PopoverHeader(accent: accent, onSettings: model.openSettings)

            CardTitle(text: offerMode.title)

            TimerTaskRow(
                model: model,
                accent: accent,
                taskPointerRegions: taskPointerRegions,
                primaryFocus: $isPrimaryButtonFocused
            )

            DialView(
                timeText: offer.timeText,
                caption: L10n.string("timer.caption.ready"),
                progress: 0,
                accent: accent,
                size: PopoverRootView.timerDialSize,
                accessibilityLabel: dialAccessibilityLabel(for: offerMode),
                accessibilityValue: L10n.format("timer.a11y.ready_value", offer.minutes),
                ambient: ambient
            )
            .padding(.top, 14)

            Spacer(minLength: 8)

            Text(bodyText)
                .font(Typo.sans(11.5))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .bottom)

            Button(action: model.performPrimaryAction) {
                PrimaryButtonLabel(title: actionTitle, icon: "play.fill")
            }
            .buttonStyle(PrimaryCTAButtonStyle(colors: modeColors, height: 49))
            .focused($isPrimaryButtonFocused)
            .accessibilityHint(actionHint)
            .padding(.top, 20)

            Button(L10n.string("completion.action.done")) {
                model.doneForNow()
            }
            .buttonStyle(QuietTextButtonStyle())
            .padding(.top, 10)

            if let error = model.errorMessage {
                ErrorNote(message: error, onDismiss: model.dismissError)
                    .padding(.top, 5)
            }
        }
    }
}
