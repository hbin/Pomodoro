import AppKit
import Combine
import PomodoroCore
import SwiftUI

@MainActor
final class PopoverController: NSObject {
    private let model: TimerModel
    private let updates: UpdateController
    private let host: NSHostingController<PopoverRootView>
    private let panel: TimerPanel
    private let reopenDelay: TimeInterval = 0.25
    private static let menuBarAnchorWidth: CGFloat = 32
    private static let panelTopGap: CGFloat = 5
    private static let screenEdgeInset: CGFloat = 8
    private var lastCloseDate: Date?
    private var settingsObservation: AnyCancellable?
    private var settingsHeightObservation: AnyCancellable?
    private var appResignObserver: NSObjectProtocol?
    private var menuTrackingObservers: [NSObjectProtocol] = []
    private var isMenuTracking = false
    private var localMouseMonitor: Any?
    var onWillShow: (() -> Void)?
    var onDidClose: (() -> Void)?

    init(model: TimerModel, updates: UpdateController) {
        self.model = model
        self.updates = updates
        let host = NSHostingController(
            rootView: PopoverRootView(model: model, updates: updates)
        )
        self.host = host
        let initialWidth = PopoverRootView.contentWidth(
            showingSettings: model.isShowingSettings
        )
        let initialHeight = PopoverRootView.contentHeight(
            showingSettings: model.isShowingSettings,
            settingsContent: model.settingsContentHeight
        )
        host.view.frame = NSRect(
            x: 0,
            y: 0,
            width: initialWidth,
            height: initialHeight
        )
        let panel = TimerPanel(
            contentRect: host.view.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        self.panel = panel
        super.init()

        panel.contentViewController = host
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .ignoresCycle,
            .transient
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.tabbingMode = .disallowed
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.onCancel = { [weak self] in
            guard let self else { return }
            if self.model.cancelTaskEditIfNeeded() {
                return
            }
            self.close()
        }
        setAppearance(
            LaunchAppearance.override
                ?? LaunchAppearance.appearance(for: model.themePreference)
        )

        settingsObservation = model.$isShowingSettings
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] isShowingSettings in
                self?.resize(for: isShowingSettings)
            }

        settingsHeightObservation = model.$settingsContentHeight
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self, self.model.isShowingSettings else { return }
                self.resize(for: true)
            }

        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.close()
            }
        }
        let notificationCenter = NotificationCenter.default
        menuTrackingObservers = [
            notificationCenter.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isMenuTracking = true
                }
            },
            notificationCenter.addObserver(
                forName: NSMenu.didEndTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isMenuTracking = false
                }
            }
        ]
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            if let self,
               !self.isMenuTracking,
               event.window !== self.panel,
               !Self.isMenuWindow(event.window) {
                self.close()
            }
            return event
        }
    }

    var isShown: Bool { panel.isVisible }

    func applyAppearance(_ preference: ThemePreference) {
        setAppearance(LaunchAppearance.appearance(for: preference))
    }

    private func setAppearance(_ appearance: NSAppearance?) {
        panel.appearance = appearance
    }

    private func resize(for isShowingSettings: Bool) {
        let width = PopoverRootView.contentWidth(showingSettings: isShowingSettings)
        let height = PopoverRootView.contentHeight(
            showingSettings: isShowingSettings,
            settingsContent: model.settingsContentHeight
        )
        guard panel.frame.width != width || panel.frame.height != height else { return }

        var frame = panel.frame
        let top = frame.maxY
        let centerX = frame.midX
        frame.size = NSSize(width: width, height: height)
        frame.origin.x = centerX - width / 2
        if panel.isVisible {
            frame.origin.y = top - height
            if let screen = panel.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                let minX = visible.minX + Self.screenEdgeInset
                let maxX = visible.maxX - width - Self.screenEdgeInset
                frame.origin.x = min(max(frame.origin.x, minX), maxX)
            }
        }
        panel.setFrame(frame, display: panel.isVisible)
        panel.invalidateShadow()
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if panel.isVisible {
            close()
            return
        }
        if let lastCloseDate, Date().timeIntervalSince(lastCloseDate) < reopenDelay {
            return
        }
        show(relativeTo: button)
    }

    func show(relativeTo button: NSStatusBarButton) {
        NSApp.activate(ignoringOtherApps: true)
        guard let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }

        let buttonRect = buttonWindow.convertToScreen(button.bounds)
        let width = PopoverRootView.contentWidth(showingSettings: model.isShowingSettings)
        let height = PopoverRootView.contentHeight(
            showingSettings: model.isShowingSettings,
            settingsContent: model.settingsContentHeight
        )
        let anchorWidth = min(Self.menuBarAnchorWidth, buttonRect.width)
        let anchorCenterX = buttonRect.maxX - anchorWidth / 2
        let visibleFrame = screen.visibleFrame
        let maxX = visibleFrame.maxX - width - Self.screenEdgeInset
        let x = min(
            max(anchorCenterX - width / 2, visibleFrame.minX + Self.screenEdgeInset),
            maxX
        )
        let y = max(
            buttonRect.minY - Self.panelTopGap - height,
            visibleFrame.minY + Self.screenEdgeInset
        )

        panel.setFrame(
            NSRect(x: x, y: y, width: width, height: height),
            display: true
        )
        onWillShow?()
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
    }

    func close() {
        guard panel.isVisible else { return }
        model.commitTaskEditIfNeeded()
        lastCloseDate = Date()
        panel.orderOut(nil)
        onDidClose?()
    }

    private static func isMenuWindow(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.level == .popUpMenu
            || window.className.contains("Menu")
    }

}

@MainActor
private final class TimerPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
