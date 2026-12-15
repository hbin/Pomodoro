import AppKit
import Combine
import PomodoroCore
import SwiftUI

@MainActor
final class PopoverController: NSObject {
    private let model: TimerModel
    private let taskPointerRegions = TaskPointerRegions()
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
    private var localMouseUpMonitor: Any?
    private var isCancelPressBegan = false

    init(model: TimerModel, updates: UpdateController) {
        self.model = model
        let host = NSHostingController(
            rootView: PopoverRootView(
                model: model,
                updates: updates,
                taskPointerRegions: taskPointerRegions
            )
        )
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
        panel.onTimerKey = { [weak self] event in
            guard let self, !self.isMenuTracking else { return false }
            return self.model.handleTimerKey(event)
        }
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
            guard let self else { return event }
            return self.handleMouseDown(event)
        }
        localMouseUpMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .leftMouseUp
        ) { [weak self] event in
            guard let self else { return event }
            return self.handleMouseUp(event)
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
        model.refreshNotificationStatus()
        panel.makeKeyAndOrderFront(nil)
        model.isPopoverVisible = panel.isVisible
        panel.invalidateShadow()
    }

    func close() {
        cancelEditorPress()
        guard panel.isVisible else { return }
        model.commitTaskEditIfNeeded()
        lastCloseDate = Date()
        panel.orderOut(nil)
        model.isPopoverVisible = false
        model.closeSettings()
    }

    private func handleMouseDown(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel else {
            cancelEditorPress()
            if !isMenuTracking, !Self.isMenuWindow(event.window) {
                close()
            }
            return event
        }
        guard event.type == .leftMouseDown else {
            cancelEditorPress()
            return event
        }
        guard model.isEditingTask, !model.isShowingSettings else {
            cancelEditorPress()
            return event
        }
        guard let point = cardPoint(for: event) else {
            cancelEditorPress()
            return event
        }

        if taskPointerRegions.cancelRect.contains(point) {
            taskPointerRegions.beginEditorPress()
            isCancelPressBegan = true
            return event
        }

        if taskPointerRegions.fieldRect.contains(point) || taskPointerRegions.optionsRect.contains(point) {
            taskPointerRegions.beginEditorPress()
            isCancelPressBegan = false
            return event
        }

        if taskPointerRegions.rowRect.contains(point) {
            taskPointerRegions.beginEditorPress()
            isCancelPressBegan = false
            taskPointerRegions.requestFieldFocus(.end)
            // Swallow row-margin downs so the field stays first responder and
            // its blur cannot commit; refocus at the end instead.
            return nil
        }

        cancelEditorPress()
        if isInsideRoundedCard(point) {
            model.commitTaskEditIfNeeded()
        } else {
            close()
        }
        return event
    }

    private func handleMouseUp(_ event: NSEvent) -> NSEvent? {
        let wasCancelPress = isCancelPressBegan
        defer {
            taskPointerRegions.endEditorPress()
            isCancelPressBegan = false
        }
        guard event.window === panel,
              model.isEditingTask,
              !model.isShowingSettings,
              wasCancelPress,
              let point = cardPoint(for: event),
              taskPointerRegions.cancelRect.contains(point) else {
            return event
        }
        model.cancelTaskEdit()
        taskPointerRegions.requestTaskRowFocus()
        return event
    }

    private func cardPoint(for event: NSEvent) -> CGPoint? {
        guard let contentView = panel.contentView else { return nil }
        let location = contentView.convert(event.locationInWindow, from: nil)
        let bounds = contentView.bounds
        return CGPoint(
            x: location.x - bounds.minX,
            y: contentView.isFlipped
                ? location.y - bounds.minY
                : bounds.maxY - location.y
        )
    }

    private func isInsideRoundedCard(_ point: CGPoint) -> Bool {
        let width = PopoverRootView.timerWidth
        let height = PopoverRootView.timerHeight
        guard point.x >= 0, point.x < width,
              point.y >= 0, point.y < height else {
            return false
        }
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        return NSBezierPath(
            roundedRect: rect,
            xRadius: 13,
            yRadius: 13
        ).contains(point)
    }

    private func cancelEditorPress() {
        taskPointerRegions.cancelEditorPress()
        isCancelPressBegan = false
    }

    private static func isMenuWindow(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.level == .popUpMenu
            || window.className.contains("Menu")
    }

}

/// The standard editing commands macOS text fields expect from the Edit menu.
///
/// The app is a menu-bar accessory (`LSUIElement`) whose main menu carries only
/// the app menu, so nothing ever sends `selectAll:`, `cut:`, `copy:`, `paste:`,
/// `undo:` or `redo:` to the field editor and the standard chords do nothing in
/// any text field. `TimerPanel` forwards those chords to the same selectors a
/// menu item would send, through the responder chain.
enum EditingKeyEquivalent {
    static let undoSelector = NSSelectorFromString("undo:")
    static let redoSelector = NSSelectorFromString("redo:")

    static func action(
        forCharacters characters: String?,
        modifierFlags: NSEvent.ModifierFlags
    ) -> Selector? {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command),
              !flags.contains(.control),
              !flags.contains(.option),
              !flags.contains(.function)
        else { return nil }

        let shifted = flags.contains(.shift)
        switch characters?.lowercased() {
        case "a":
            return shifted ? nil : #selector(NSText.selectAll(_:))
        case "c":
            return shifted ? nil : #selector(NSText.copy(_:))
        case "v":
            return shifted ? nil : #selector(NSText.paste(_:))
        case "x":
            return shifted ? nil : #selector(NSText.cut(_:))
        case "z":
            return shifted ? redoSelector : undoSelector
        default:
            return nil
        }
    }
}

extension TimerModel {
    // Only unhandled keys reach the panel. Focused controls retain their
    // native activation keys, and a field editor owns the entire keystroke.
    func handleTimerKey(_ event: NSEvent) -> Bool {
        guard !isShowingSettings, !isEditingTask,
              event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else {
            return false
        }
        switch event.specialKey {
        case .leftArrow, .rightArrow:
            guard isIdle else { return false }
            let offset = event.specialKey == .leftArrow ? -1 : 1
            if let mode = IdleMode(phase: idlePhase).neighbour(by: offset) {
                selectIdlePhase(mode.phase)
            }
        case .carriageReturn, .enter:
            if !event.isARepeat { performPrimaryAction() }
        default:
            guard event.charactersIgnoringModifiers == " " else { return false }
            if !event.isARepeat { performPrimaryAction() }
        }
        return true
    }
}

@MainActor
private final class TimerPanel: NSPanel {
    var onTimerKey: ((NSEvent) -> Bool)?
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1B}",
           event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) {
            if !event.isARepeat { onCancel?() }
            return
        }
        if !(firstResponder is NSTextView), onTimerKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) {
            return true
        }
        guard event.type == .keyDown,
              let action = EditingKeyEquivalent.action(
                  forCharacters: event.charactersIgnoringModifiers,
                  modifierFlags: event.modifierFlags
              )
        else { return false }
        if NSApp.sendAction(action, to: nil, from: nil) {
            return true
        }
        // Undo and redo reach the window's undo manager, which is not in the
        // responder chain for every field editor.
        guard action == EditingKeyEquivalent.undoSelector
                || action == EditingKeyEquivalent.redoSelector,
              let undoManager
        else { return false }
        let isRedo = action == EditingKeyEquivalent.redoSelector
        guard isRedo ? undoManager.canRedo : undoManager.canUndo else {
            return false
        }
        if isRedo {
            undoManager.redo()
        } else {
            undoManager.undo()
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
