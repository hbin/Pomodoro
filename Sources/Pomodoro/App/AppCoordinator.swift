import AppKit
import PomodoroCore

@MainActor
final class AppCoordinator: NSObject, NSMenuItemValidation {
    private let model: TimerModel
    private let statusItem: StatusItemController
    private let popover: PopoverController
    private let updates: UpdateController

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

        menu.addItem(makeSettingsMenuItem())

        menu.addItem(makeCheckForUpdatesMenuItem())
        menu.addItem(.separator())

        menu.addItem(makeQuitMenuItem())
        return menu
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
