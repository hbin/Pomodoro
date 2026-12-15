import AppKit
import PomodoroCore

@MainActor
final class AppCoordinator: NSObject, NSMenuItemValidation {
    private let model: TimerModel
    private let statusItem: StatusItemController
    private let popover: PopoverController
    private let updates: UpdateController
    private weak var statusMenu: NSMenu?
    private var statusMenuSnapshot: TimerState?

    private enum TimerAction {
        case start(Phase)
        case primary
        case end
        case done
    }

    override init() {
        let model = TimerModel()
        let updates = UpdateController()
        self.model = model
        self.statusItem = StatusItemController()
        self.updates = updates
        self.popover = PopoverController(model: model, updates: updates)
        super.init()

        statusItem.onClick = { [weak self] in
            self?.togglePopover()
        }
        statusItem.onRightClick = { [weak self] in
            self?.makeStatusMenu()
        }
        model.onMenuBarChange = { [weak self] descriptor in
            self?.statusItem.update(descriptor)
            self?.refreshStatusMenu(descriptor)
        }
        model.onAppearanceChange = { [weak self] preference in
            self?.applyAppearance(preference)
        }
        model.onLanguageChange = { [weak self] in
            self?.buildMainMenu()
        }
    }

    func start() {
        if LaunchAppearance.override == nil {
            applyAppearance(model.themePreference)
        }
        buildMainMenu()
        model.activate()

        let shouldOpenSettings = CommandLine.arguments.contains("--open-settings")
        if shouldOpenSettings {
            model.openSettings()
        }

        let shouldOpenOnLaunch = model.isFirstRun
            || model.errorMessage != nil
            || CommandLine.arguments.contains("--open-popover")
            || shouldOpenSettings
        if shouldOpenOnLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.showPopover()
            }
        }

        updates.start()
    }

    func shutdown() {
        model.commitTaskEditIfNeeded()
        model.saveNow()
    }

    private func showPopover() {
        guard let button = statusItem.anchorButton else { return }
        popover.show(relativeTo: button)
    }

    private func togglePopover() {
        guard let button = statusItem.anchorButton else { return }
        popover.toggle(relativeTo: button)
    }

    private func applyAppearance(_ preference: ThemePreference) {
        NSApp.appearance = LaunchAppearance.appearance(for: preference)
        popover.applyAppearance(preference)
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "Pomodoro")
        appItem.submenu = appMenu

        let about = NSMenuItem(
            title: L10n.string("menu.about"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        about.target = NSApp
        appMenu.addItem(about)

        appMenu.addItem(makeCheckForUpdatesMenuItem())
        appMenu.addItem(.separator())

        appMenu.addItem(makeSettingsMenuItem())
        appMenu.addItem(.separator())

        appMenu.addItem(makeQuitMenuItem())

        NSApp.mainMenu = mainMenu
    }

    private func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        statusMenu = menu
        statusMenuSnapshot = model.snapshot

        func addAction(_ title: String, _ action: TimerAction) {
            let item = menu.addItem(withTitle: title, action: #selector(performTimerAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
        }

        if model.isIdle {
            for phase in Phase.allCases {
                addAction(startTitle(phase, minutes: model.durations.minutes(for: phase)), .start(phase))
            }
        } else {
            let status = menu.addItem(withTitle: model.menuBarDescriptor.statusText, action: nil, keyEquivalent: "")
            status.isEnabled = false
            if model.isCompleted {
                let offer = model.completionOffer
                addAction(startTitle(offer.phase, minutes: offer.minutes), .primary)
                addAction(L10n.string("completion.action.done"), .done)
            } else {
                let primary = model.isPaused
                    ? L10n.string("timer.action.resume")
                    : L10n.string("timer.action.pause")
                let end = model.isBreak
                    ? L10n.string("timer.action.end_break")
                    : L10n.string("timer.action.end_focus")
                addAction(primary, .primary)
                addAction(end, .end)
            }
        }
        if let summary = model.todayFocusSummary() {
            let title = L10n.format("menu.today_focus_summary", summary.minutes, summary.completed)
            let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
        }
        menu.addItem(.separator())

        menu.addItem(makeSettingsMenuItem())
        menu.addItem(makeCheckForUpdatesMenuItem())
        menu.addItem(.separator())

        menu.addItem(makeQuitMenuItem())
        return menu
    }

    private func startTitle(_ phase: Phase, minutes: Int) -> String {
        switch phase {
        case .focus: L10n.count("menu.start_focus", minutes)
        case .shortBreak: L10n.count("menu.start_short_break", minutes)
        case .longBreak: L10n.count("menu.start_long_break", minutes)
        }
    }

    private func refreshStatusMenu(_ descriptor: MenuBarDescriptor) {
        guard let statusMenu else { return }
        // The ticker continues in AppKit's menu tracking run loop. Never replace
        // an action under the pointer when an interval ends or auto-starts.
        guard statusMenuSnapshot == model.snapshot else {
            statusMenu.cancelTracking()
            return
        }
        if descriptor.isActive {
            statusMenu.item(at: 0)?.title = descriptor.statusText
        }
    }

    @objc
    private func performTimerAction(_ sender: NSMenuItem) {
        guard let statusMenu, sender.menu === statusMenu,
              statusMenuSnapshot == model.snapshot,
              let action = sender.representedObject as? TimerAction else { return }
        switch action {
        case .start(let phase):
            model.selectIdlePhase(phase)
            model.startIdleInterval()
        case .primary:
            model.performPrimaryAction()
        case .end:
            model.endInterval()
        case .done:
            model.doneForNow()
        }
    }

    private func makeSettingsMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: L10n.string("menu.settings"),
            action: #selector(openSettingsFromMenu),
            keyEquivalent: ","
        )
        item.target = self
        return item
    }

    private func makeCheckForUpdatesMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: L10n.string("menu.check_for_updates"),
            action: #selector(checkForUpdatesFromMenu(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.isEnabled = updates.canCheckForUpdates
        return item
    }

    private func makeQuitMenuItem() -> NSMenuItem {
        let item = NSMenuItem(
            title: L10n.string("menu.quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        item.target = NSApp
        return item
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdatesFromMenu(_:)) {
            return updates.canCheckForUpdates
        }
        return true
    }

    @objc
    private func openSettingsFromMenu() {
        model.openSettings()
        if !popover.isShown {
            showPopover()
        }
    }

    @objc
    private func checkForUpdatesFromMenu(_ sender: Any?) {
        popover.close()
        updates.checkForUpdates()
    }
}
