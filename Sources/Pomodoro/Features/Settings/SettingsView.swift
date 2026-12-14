import AppKit
import SwiftUI
import PomodoroCore
import UserNotifications

struct SettingsView: View {
    @ObservedObject var model: TimerModel
    @ObservedObject var updates: UpdateController
    @Binding var showsUpdatePanel: Bool
    let onQuit: () -> Void
    let onClose: () -> Void
    let onContentHeight: (CGFloat) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var editingDuration: Phase?
    @FocusState private var focusedDuration: Phase?
    @State private var scrolledHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 0) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(L10n.string("settings.title"))
                                .font(Typo.serif(29))
                                .foregroundStyle(palette.ink)
                                .frame(minHeight: Typo.lineHeight(29), alignment: .leading)
                            Spacer(minLength: 8)
                            Button {
                                onClose()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 32, height: 32)
                                    .foregroundStyle(palette.mutedInk)
                                    .background { Circle().fill(palette.plaque.opacity(0.42)) }
                                    .overlay {
                                        Circle().strokeBorder(
                                            palette.brass.opacity(0.30),
                                            lineWidth: 1
                                        )
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.string("settings.back"))
                            .help(L10n.string("settings.back"))
                        }
                        if model.isRunning || model.isPaused {
                            Text(L10n.string("settings.durations.next_interval"))
                                .font(Typo.sans(11))
                                .foregroundStyle(palette.secondaryText)
                                .padding(.top, 4)
                        }

                        sectionHeader(L10n.string("settings.section.timer"))

                        durationHeader

                        durationColumns
                            .padding(.top, 6)
                            .padding(.bottom, 12)

                        settingRow(
                            title: L10n.string("settings.focus.auto_break.title"),
                            detail: L10n.string("settings.focus.auto_break.detail"),
                            isOn: Binding(
                                get: { model.autoStartBreak },
                                set: { model.setAutoStartBreak($0) }
                            )
                        )

                        settingRow(
                            title: L10n.string("settings.focus.auto_pomodoro.title"),
                            detail: L10n.string("settings.focus.auto_pomodoro.detail"),
                            isOn: Binding(
                                get: { model.autoStartFocus },
                                set: { model.setAutoStartFocus($0) }
                            )
                        )
                        .padding(.top, 8)

                        if model.autoStartBreak && model.autoStartFocus {
                            Text(L10n.string("settings.focus.continuous_detail"))
                                .font(Typo.sans(11))
                                .foregroundStyle(palette.secondaryText)
                                .padding(.top, 4)
                        }

                        sectionHeader(L10n.string("settings.section.sound"))

                        chimeSoundPickerRow

                        tickSoundPickerRow
                            .padding(.top, 10)

                        sectionHeader(L10n.string("settings.section.menu_bar"))

                        settingRow(
                            title: L10n.string("settings.menu_bar.minutes.title"),
                            detail: L10n.string("settings.menu_bar.minutes.detail"),
                            isOn: Binding(
                                get: { model.showMenuBarMinutes },
                                set: { model.setShowMenuBarMinutes($0) }
                            )
                        )

                        sectionHeader(L10n.string("settings.section.appearance"))

                        appearancePicker

                        languageRow
                            .padding(.top, 12)

                        sectionHeader(L10n.string("settings.section.notifications"))

                        HStack(spacing: 8) {
                            Circle()
                                .fill(notificationColor)
                                .frame(width: 6, height: 6)
                            Text(model.notificationStatusText)
                                .font(Typo.sans(12, weight: "Medium"))
                                .foregroundStyle(palette.ink.opacity(0.86))
                                .frame(minHeight: Typo.lineHeight(12), alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            if model.notificationStatus == .notDetermined {
                                Button(L10n.string("settings.notifications.request")) {
                                    model.requestNotificationAuthorization()
                                }
                                .buttonStyle(QuietTextButtonStyle())
                            } else {
                                Button(L10n.string("settings.notifications.open")) {
                                    model.openNotificationSettings()
                                }
                                .buttonStyle(QuietTextButtonStyle())
                            }
                        }

                        if model.notificationStatus == .denied {
                            Text(L10n.string("settings.notifications.denied_detail"))
                                .font(Typo.sans(11))
                                .foregroundStyle(palette.secondaryText)
                                .frame(minHeight: Typo.lineHeight(11), alignment: .leading)
                                .padding(.top, 1)
                        }
                    }
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        scrolledHeight = height
                        reportNeededHeight()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)

                if let error = model.errorMessage {
                    ErrorNote(message: error, onDismiss: model.dismissError)
                        .padding(.top, 8)
                        .padding(.bottom, 8)
                }

                Hairline()
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Text(versionText)
                            .font(Typo.sans(10))
                            .foregroundStyle(palette.secondaryText)
                        UpdateDot(
                            hasUpdate: updates.hasUpdate,
                            isExpanded: showsUpdatePanel,
                            language: model.activeLanguage
                        ) {
                            if showsUpdatePanel {
                                showsUpdatePanel = false
                            } else {
                                editingDuration = nil
                                showsUpdatePanel = true
                            }
                        }
                    }
                    Spacer()
                    Button(L10n.string("settings.quit")) {
                        onQuit()
                    }
                    .buttonStyle(QuietTextButtonStyle())
                }
                .padding(.top, 7)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    footerHeight = height
                    reportNeededHeight()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if showsUpdatePanel {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        showsUpdatePanel = false
                    }
                    .accessibilityHidden(true)
                    .zIndex(1)

                UpdatePanel(
                    updates: updates,
                    language: model.activeLanguage,
                    onInstall: {
                        showsUpdatePanel = false
                        updates.installUpdate()
                    },
                    onCheck: {
                        showsUpdatePanel = false
                        updates.checkForUpdates()
                    },
                    onClose: {
                        showsUpdatePanel = false
                    }
                )
                .frame(maxWidth: 304)
                .padding(.bottom, 42)
                .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            model.refreshNotificationStatus()
        }
    }

    /// The card grows to this height, so the scrolling content and the footer
    /// never compete for the same space.
    private func reportNeededHeight() {
        guard scrolledHeight > 0, footerHeight > 0 else { return }
        onContentHeight(scrolledHeight + footerHeight + 0.7)
    }

    private var chimeSoundPickerRow: some View {
        let available = SoundPlayer.availableChimeSounds
        return SoundPickerRow(
            title: L10n.string("settings.sound.chime.title"),
            detail: L10n.string("settings.sound.chime.detail"),
            selection: model.chimeSound,
            options: ChimeSound.allCases,
            name: { $0.displayName },
            isOptionEnabled: { available.contains($0) },
            unavailableLabel: L10n.string("settings.sound.chime_sound.unavailable"),
            previewLabel: L10n.string("settings.sound.chime.preview"),
            onPreview: model.chimeEnabled ? { model.previewChimeSound() } : nil,
            onSelect: { model.setChimeSound($0) }
        )
    }

    private var tickSoundPickerRow: some View {
        let available = SoundPlayer.availableTickSounds
        return SoundPickerRow(
            title: L10n.string("settings.sound.tick.title"),
            detail: L10n.string("settings.sound.tick.detail"),
            selection: model.tickSound,
            options: TickSound.allCases,
            name: { $0.displayName },
            isOptionEnabled: { available.contains($0) },
            unavailableLabel: L10n.string("settings.sound.tick_sound.unavailable"),
            previewLabel: L10n.string("settings.sound.tick.preview"),
            onPreview: model.tickEnabled ? { model.previewTickSound() } : nil,
            onSelect: { model.setTickSound($0) }
        )
    }

    private var appearancePicker: some View {
        HStack(spacing: 6) {
            ForEach(ThemePreference.allCases, id: \.self) { preference in
                let isSelected = model.themePreference == preference
                Button {
                    model.setThemePreference(preference)
                } label: {
                    Text(preference.title)
                        .font(Typo.sans(11.5, weight: isSelected ? "DemiBold" : "Medium"))
                        .foregroundStyle(isSelected ? palette.boneTop : palette.ink.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? palette.ink : palette.plaque.opacity(0.28))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? palette.ink : palette.brass.opacity(0.42),
                                            lineWidth: 1
                                        )
                                }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.format("settings.appearance.theme_a11y", preference.title))
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }

    private var languageRow: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsRowHeading(title: L10n.string("settings.language.title"))
            Spacer(minLength: 8)
            languageMenu
        }
    }

    private var languageMenu: some View {
        Menu {
            Toggle(
                isOn: Binding(
                    get: { model.languagePreference == .system },
                    set: { isOn in
                        if isOn {
                            model.setLanguagePreference(.system)
                        }
                    }
                )
            ) {
                Text(L10n.string("settings.language.system"))
            }

            Divider()

            ForEach(AppLanguage.allCases) { language in
                Toggle(
                    isOn: Binding(
                        get: { model.languagePreference == .language(language) },
                        set: { isOn in
                            if isOn {
                                model.setLanguagePreference(.language(language))
                            }
                        }
                    )
                ) {
                    Text(language.autonym)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: 10.5, weight: .medium))
                    .accessibilityHidden(true)
                Text(model.languagePreference.title)
                    .font(Typo.sans(11.5, weight: "Medium"))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.ink.opacity(0.84))
        }
        .settingsMenuChrome(
            label: L10n.string("settings.language.title"),
            value: model.languagePreference.title,
            help: model.languagePreference.detail
        )
    }

    private var notificationColor: Color {
        switch model.notificationStatus {
        case .authorized, .provisional, .ephemeral:
            palette.sage
        case .denied:
            palette.tomato
        default:
            palette.brass
        }
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        return "v\(version)"
    }

    private func sectionHeader(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline(height: 1)
                .padding(.top, 14)
            Text(text)
                .font(Typo.label(10))
                .tracking(Typo.tracking(1.5))
                .foregroundStyle(palette.secondaryText)
                .frame(minHeight: Typo.lineHeight(10), alignment: .leading)
                .padding(.vertical, 9)
        }
    }

    private func settingRow(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsRowHeading(title: title)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(palette.tomato)
                .controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityHint(detail)
        }
        .frame(minHeight: 24)
        .help(detail)
    }

    private var durationHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                durationHeaderTitle
                durationResetControl
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 2) {
                durationHeaderTitle
                durationResetControl
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var durationHeaderTitle: some View {
        Text(L10n.string("settings.durations.time_header"))
            .font(Typo.sans(10.5, weight: "Medium"))
            .foregroundStyle(palette.ink.opacity(0.84))
            .frame(minHeight: Typo.lineHeight(10.5), alignment: .leading)
    }

    /// The reset label always occupies its slot, even when no length differs
    /// from its default. The hidden state is an inert text placeholder: it keeps
    /// the horizontal branch from re-fitting and reserves the fallback branch's
    /// second line, but it has no button, no hit target, and no accessibility
    /// element.
    private var durationResetControl: some View {
        Group {
            if !model.durations.isDefault {
                Button {
                    resetDurations()
                } label: {
                    durationResetLabel
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.string("settings.durations.reset_help"))
                .accessibilityLabel(L10n.string("settings.durations.reset"))
                .accessibilityHint(L10n.string("settings.durations.reset_a11y_hint"))
            } else {
                durationResetLabel
                    .hidden()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }

    private var durationResetLabel: some View {
        Text(L10n.string("settings.durations.reset"))
            .font(Typo.sans(9.5, weight: "Medium"))
            .foregroundStyle(palette.mutedInk)
            .frame(minHeight: Typo.lineHeight(10.5), alignment: .center)
    }

    private var durationColumns: some View {
        HStack(alignment: .top, spacing: 8) {
            durationColumn(.focus, title: L10n.string("timer.mode.focus"))
            durationColumn(.shortBreak, title: L10n.string("timer.mode.short_break"))
            durationColumn(.longBreak, title: L10n.string("timer.mode.long_break"))
        }
    }

    private func durationColumn(_ phase: Phase, title: String) -> some View {
        DurationColumn(
            phase: phase,
            title: title,
            minutes: model.durations.minutes(for: phase),
            isEditing: editingDuration == phase,
            range: IntervalDurations.allowedMinutes,
            focus: $focusedDuration,
            onBeginEditing: { editingDuration = phase },
            onEndEditing: {
                if editingDuration == phase {
                    editingDuration = nil
                }
            },
            onChange: { model.setDurationMinutes($0, for: phase) }
        )
    }

    /// Ends any active edit first so its draft cannot land after the reset,
    /// then restores and moves keyboard focus to the focus duration.
    private func resetDurations() {
        editingDuration = nil
        DispatchQueue.main.async {
            model.resetDurationsToDefaults()
            focusedDuration = .focus
        }
    }
}
