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
                        HStack(alignment: .top, spacing: 8) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 12) {
                                    timerHeading
                                    durationResetControl
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    timerHeading
                                    durationResetControl
                                }
                            }
                            Spacer(minLength: 0)
                            Button(action: onClose) {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(IconButtonStyle())
                            .overlay { Circle().strokeBorder(palette.brass.opacity(0.30), lineWidth: 1) }
                            .accessibilityLabel(L10n.string("settings.back"))
                            .help(L10n.string("settings.back"))
                        }
                        if model.isRunning || model.isPaused {
                            Text(L10n.string("settings.durations.next_interval"))
                                .font(Typo.sans(11))
                                .foregroundStyle(palette.secondaryText)
                                .padding(.top, 4)
                        }

                        durationColumns
                            .padding(.top, 10)
                            .padding(.bottom, 14)

                        longBreakIntervalRow
                            .padding(.bottom, 10)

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
                        .padding(.top, 12)

                        if model.autoStartBreak && model.autoStartFocus {
                            Text(L10n.string("settings.focus.continuous_detail"))
                                .font(Typo.sans(11))
                                .foregroundStyle(palette.secondaryText)
                                .padding(.top, 4)
                        }

                        sectionHeader(L10n.string("settings.section.sound_notifications"))

                        chimeSoundPickerRow
                        tickSoundPickerRow
                            .padding(.top, 10)
                        notificationRow
                            .padding(.top, 10)

                        sectionHeader(L10n.string("settings.section.general"))

                        settingRow(
                            title: L10n.string("settings.menu_bar.minutes.title"),
                            detail: L10n.string("settings.menu_bar.minutes.detail"),
                            isOn: Binding(
                                get: { model.showMenuBarMinutes },
                                set: { model.setShowMenuBarMinutes($0) }
                            )
                        )

                        HStack(spacing: 8) {
                            SettingsRowHeading(title: L10n.string("settings.appearance.title"))
                            Spacer(minLength: 0)
                            appearancePicker
                        }
                        .padding(.top, 12)

                        languageRow
                            .padding(.top, 12)
                    }
                    .padding(.bottom, 16)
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
                        UpdateSettingsButton(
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
        HStack(spacing: 2) {
            ForEach(ThemePreference.allCases, id: \.self) { preference in
                let isSelected = model.themePreference == preference
                Button {
                    model.setThemePreference(preference)
                } label: {
                    Text(preference.title)
                        .font(Typo.sans(11.5, weight: isSelected ? "DemiBold" : "Medium"))
                        .foregroundStyle(isSelected ? palette.boneTop : palette.ink.opacity(0.8))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(palette.ink)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.format("settings.appearance.theme_a11y", preference.title))
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(3)
        .frame(width: 208)
        .settingsControlBackground()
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
        .settingsPickerFrame()
    }

    private var notificationRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                SettingsRowHeading(title: L10n.string("settings.notifications.title"))
                Spacer(minLength: 0)
                Circle()
                    .fill(notificationColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(model.notificationStatusText)
                    .font(Typo.sans(11.5, weight: "Medium"))
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if model.notificationStatus == .notDetermined {
                    Button(L10n.string("settings.notifications.request")) {
                        model.requestNotificationAuthorization()
                    }
                    .buttonStyle(QuietTextButtonStyle())
                } else if model.notificationStatus == .denied {
                    Button(L10n.string("settings.notifications.open")) {
                        model.openNotificationSettings()
                    }
                    .buttonStyle(QuietTextButtonStyle())
                } else {
                    Button(action: model.openNotificationSettings) {
                        Image(systemName: "arrow.up.right")
                    }
                    .buttonStyle(IconButtonStyle())
                    .accessibilityLabel(L10n.string("settings.notifications.open"))
                    .help(L10n.string("settings.notifications.open"))
                }
            }
            .frame(minHeight: 28)
            if model.notificationStatus == .denied {
                Text(L10n.string("settings.notifications.denied_detail"))
                    .font(Typo.sans(11))
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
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

    private var timerHeading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            SettingsRowHeading(title: L10n.string("settings.section.timer"))
                .accessibilityAddTraits(.isHeader)
            Text(L10n.string("settings.durations.unit"))
                .font(Typo.sans(12))
                .foregroundStyle(palette.secondaryText)
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Typo.label(11))
            .tracking(Typo.tracking(1.3))
            .foregroundStyle(palette.secondaryText)
            .accessibilityAddTraits(.isHeader)
    }

    private func sectionHeader(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline(height: 1)
                .padding(.top, 14)
            sectionTitle(text)
                .frame(minHeight: Typo.lineHeight(11), alignment: .leading)
                .padding(.vertical, 11)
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

    // Reserve the reset slot so editing a duration never shifts the row.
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

    private var longBreakIntervalRow: some View {
        let title = L10n.string("settings.long_break_interval.title")
        let value = L10n.format("settings.long_break_interval.value", model.longBreakInterval)
        return HStack(spacing: 12) {
            SettingsRowHeading(title: title)
            Spacer(minLength: 8)
            Menu {
                ForEach(TimerEngine.allowedLongBreakIntervals, id: \.self) { interval in
                    Toggle(isOn: Binding(
                        get: { model.longBreakInterval == interval },
                        set: { isOn in
                            if isOn { model.setLongBreakInterval(interval) }
                        }
                    )) {
                        Text(L10n.format("settings.long_break_interval.value", interval))
                    }
                }
            } label: {
                Text(value)
                    .font(Typo.sans(11.5, weight: "Medium"))
                    .foregroundStyle(palette.ink.opacity(0.84))
                    .lineLimit(1)
            }
            .settingsMenuChrome(
                label: title,
                value: value,
                help: L10n.string("settings.long_break_interval.help")
            )
            .frame(width: 128, height: 30)
            .settingsControlBackground()
        }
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
