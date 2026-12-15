import AppKit
import Observation
import PomodoroCore
import SwiftUI

@MainActor
@Observable
final class TaskPointerRegions {
    static let coordinateSpaceName = "timerCard"

    var rowRect: CGRect = .null
    var fieldRect: CGRect = .null
    var cancelRect: CGRect = .null
    var optionsRect: CGRect = .null
    private(set) var focusRequest = 0
    private(set) var rowFocusRequest = 0
    private(set) var focusPlacement: TaskFieldCaretPlacement = .end

    private var suppressesEditorPressBlur = false

    func beginEditorPress() {
        suppressesEditorPressBlur = true
    }

    func consumeEditorPressSuppression() -> Bool {
        let suppressed = suppressesEditorPressBlur
        suppressesEditorPressBlur = false
        return suppressed
    }

    func endEditorPress() {
        suppressesEditorPressBlur = false
    }

    func cancelEditorPress() {
        endEditorPress()
    }

    func requestFieldFocus(_ placement: TaskFieldCaretPlacement) {
        focusPlacement = placement
        focusRequest &+= 1
    }

    func requestTaskRowFocus() {
        rowFocusRequest &+= 1
    }
}

enum TaskFieldCaretPlacement {
    case start
    case end
}

struct TimerTaskRow: View {
    @ObservedObject var model: TimerModel
    let accent: Color
    let taskPointerRegions: TaskPointerRegions
    let primaryFocus: FocusState<Bool>.Binding

    var body: some View {
        CurrentTaskLine(
            mode: model.currentTaskRowMode,
            taskTitle: model.isCreatingTask ? nil : model.currentTask?.title,
            isEditing: model.isEditingTask,
            draft: model.taskDraft,
            accent: accent,
            onBeginEdit: model.beginTaskEdit,
            onDraftChange: model.updateTaskDraft,
            onCommit: model.commitTaskEdit,
            onCommitImplicit: model.commitTaskEditIfNeeded,
            onCancel: model.cancelTaskEdit,
            recentTasks: model.recentTasks,
            canCreateTask: model.currentTask != nil && !model.isCreatingTask,
            onNewTask: model.beginNewTask,
            onSelectRecentTask: model.selectRecentTask,
            taskPointerRegions: taskPointerRegions,
            onCommitAndFocusPrimary: {
                model.commitTaskEditIfNeeded()
                DispatchQueue.main.async { primaryFocus.wrappedValue = true }
            }
        )
        .padding(.top, 6)
    }
}

struct CurrentTaskLine: View {
    static let slotHeight: CGFloat = 16

    let mode: CurrentTaskRowMode
    let taskTitle: String?
    let isEditing: Bool
    let draft: String
    let accent: Color
    let onBeginEdit: () -> Void
    let onDraftChange: (String) -> Void
    let onCommit: () -> Void
    let onCommitImplicit: () -> Void
    let onCancel: () -> Void
    let recentTasks: [TaskIdentity]
    let canCreateTask: Bool
    let onNewTask: () -> Void
    let onSelectRecentTask: (UUID) -> Void
    var taskPointerRegions: TaskPointerRegions? = nil
    var onCommitAndFocusPrimary: (() -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    @FocusState private var isFieldFocused: Bool
    @FocusState private var isCancelFocused: Bool
    @FocusState private var isTaskButtonFocused: Bool
    @State private var measuredTextWidth: CGFloat = 0
    @State private var suppressBlurCommit = false
    @State private var pendingTaskButtonFocus = false

    private var palette: Palette { Palette.forScheme(scheme) }
    private var placeholder: String { L10n.string("timer.task.placeholder") }
    private var isEditingRow: Bool { mode == .editable && isEditing }
    private var hasOptions: Bool { canCreateTask || !recentTasks.isEmpty }
    private var fieldWidth: CGFloat {
        min(max(measuredTextWidth + 6, 120), hasOptions ? 220 : 279)
    }
    private var editingText: String {
        draft.isEmpty ? placeholder : draft
    }

    var body: some View {
        Group {
            switch mode {
            case .hidden:
                hiddenRow
            case .readOnly:
                ReadOnlyTaskLine(taskTitle: taskTitle, ink: palette.ink)
            case .editable:
                editableRow
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.slotHeight)
        .overlay(alignment: .leading) {
            if isEditingRow, hasOptions { taskOptions }
        }
        .background {
            pointerRegionReader
        }
        .onChange(of: mode) { _, newMode in
            if newMode != .editable {
                pendingTaskButtonFocus = false
            }
        }
    }

    private var hiddenRow: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var editableRow: some View {
        if isEditingRow {
            editor
        } else {
            taskButton
        }
    }

    private var taskButton: some View {
        Button(action: beginEditing) {
            HStack(spacing: 4) {
                Text(taskTitle ?? placeholder)
                    .font(Typo.sans(12.5))
                    .foregroundStyle(taskTitle == nil ? palette.mutedInk : palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if taskTitle != nil {
                    Image(systemName: "pencil")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.mutedInk)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(height: 28)
        .focused($isTaskButtonFocused)
        .onAppear(perform: focusTaskButtonAfterCommit)
        .accessibilityLabel(Text(taskButtonLabel))
        .help(taskTitle ?? placeholder)
    }

    private var editor: some View {
        ZStack(alignment: .leading) {
            TextField(
                "",
                text: draftBinding,
                prompt: Text(placeholder)
                    .foregroundStyle(palette.mutedInk)
            )
            .textFieldStyle(.plain)
            .font(Typo.sans(12.5))
            .foregroundStyle(palette.ink)
            .tint(accent)
            .multilineTextAlignment(.center)
            .lineLimit(1)
            .focused($isFieldFocused)
            .focusEffectDisabled()
            .frame(width: fieldWidth, height: 16)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.brass)
                    .frame(height: 1)
                    .offset(y: 2)
            }
            .onSubmit {
                commitEditing()
            }
            .onExitCommand(perform: cancelEditing)
            .onKeyPress(.escape) {
                cancelEditing()
                return .handled
            }
            .onKeyPress(keys: [.tab], phases: .down) { press in
                if press.modifiers.contains(.shift) {
                    commitEditing(implicit: true, focusTaskButton: true)
                } else {
                    suppressBlurCommit = true
                    isCancelFocused = true
                    DispatchQueue.main.async {
                        suppressBlurCommit = false
                    }
                }
                return .handled
            }
            .onChange(of: isFieldFocused) { _, focused in
                let event = NSApp.currentEvent
                guard !focused, !suppressBlurCommit else { return }
                guard taskPointerRegions?.consumeEditorPressSuppression() != true else {
                    return
                }
                if event?.type == .keyDown,
                   event?.keyCode == 48,
                   event?.modifierFlags.contains(.shift) == true {
                    pendingTaskButtonFocus = true
                }
                onCommitImplicit()
            }
            .onAppear {
                focusField(at: .end)
            }
            .accessibilityLabel(Text(editorAccessibilityLabel))
            .accessibilityValue(Text(draft))
            .help(editingText)

            Button(action: cancelEditing) {
                Color.clear
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 28, height: 28)
            .offset(x: fieldWidth)
            .focused($isCancelFocused)
            .onKeyPress(.escape) {
                cancelEditing()
                return .handled
            }
            .onKeyPress(keys: [.tab], phases: .down) { press in
                if press.modifiers.contains(.shift) {
                    isCancelFocused = false
                    DispatchQueue.main.async {
                        guard isEditingRow else { return }
                        isFieldFocused = true
                    }
                } else if let onCommitAndFocusPrimary {
                    onCommitAndFocusPrimary()
                } else {
                    onCommitImplicit()
                }
                return .handled
            }
            .accessibilityLabel(Text(L10n.string("timer.task.a11y.cancel")))
            .help(L10n.string("timer.task.a11y.cancel"))

            ZStack {
                Circle()
                    .fill(palette.plaque)
                    .frame(width: 13, height: 13)
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .semibold))
                    .foregroundStyle(palette.mutedInk)
            }
            .frame(width: 13, height: 13)
            .offset(x: fieldWidth + 8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(width: fieldWidth + 21, height: 16, alignment: .leading)
        .background(alignment: .leading) {
            textMeasurement
        }
        .onPreferenceChange(CurrentTaskTextWidthKey.self) { width in
            measuredTextWidth = width
        }
        .onChange(of: isEditing) { _, editing in
            if editing {
                pendingTaskButtonFocus = false
                isTaskButtonFocused = false
                focusField(at: .end)
            } else {
                isFieldFocused = false
                isCancelFocused = false
            }
        }
        .onChange(of: taskPointerRegions?.focusRequest ?? 0) { _, _ in
            guard isEditingRow, let taskPointerRegions else { return }
            switch taskPointerRegions.focusPlacement {
            case .start:
                focusField(at: .start)
            case .end:
                focusField(at: .end)
            }
        }
        .onChange(of: taskPointerRegions?.rowFocusRequest ?? 0) { _, _ in
            guard !isEditingRow else { return }
            pendingTaskButtonFocus = true
            focusTaskButtonAfterCommit()
        }
    }

    private var taskOptions: some View {
        Menu {
            if canCreateTask {
                Button(L10n.string("timer.task.new")) {
                    onNewTask()
                    focusField(at: .start)
                }
            }
            if !recentTasks.isEmpty {
                Section(L10n.string("timer.task.recent")) {
                    ForEach(recentTasks, id: \.id) { task in
                        Button(task.title) {
                            pendingTaskButtonFocus = true
                            onSelectRecentTask(task.id)
                        }
                    }
                }
            }
        } label: {
            Label(L10n.string("timer.task.options"), systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .font(.system(size: 13))
                .foregroundStyle(palette.mutedInk)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 28, height: 28)
        .accessibilityLabel(L10n.string("timer.task.options"))
        .help(L10n.string("timer.task.options"))
    }

    private var pointerRegionReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear {
                    publishPointerRegions(
                        for: proxy.frame(in: .named(TaskPointerRegions.coordinateSpaceName))
                    )
                }
                .onChange(
                    of: proxy.frame(in: .named(TaskPointerRegions.coordinateSpaceName))
                ) { _, frame in
                    publishPointerRegions(for: frame)
                }
                .onChange(of: fieldWidth) { _, _ in
                    publishPointerRegions(
                        for: proxy.frame(in: .named(TaskPointerRegions.coordinateSpaceName))
                    )
                }
                .onChange(of: hasOptions) { _, _ in
                    publishPointerRegions(
                        for: proxy.frame(in: .named(TaskPointerRegions.coordinateSpaceName))
                    )
                }
                .onChange(of: isEditing) { _, _ in
                    publishPointerRegions(
                        for: proxy.frame(in: .named(TaskPointerRegions.coordinateSpaceName))
                    )
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var textMeasurement: some View {
        Text(editingText)
            .font(Typo.sans(12.5))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .hidden()
            .accessibilityHidden(true)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: CurrentTaskTextWidthKey.self,
                        value: proxy.size.width
                    )
                }
            }
    }

    private var taskButtonLabel: String {
        if let taskTitle {
            return L10n.format("timer.task.a11y.edit", taskTitle)
        }
        return L10n.string("timer.task.a11y.add")
    }

    private var editorAccessibilityLabel: String {
        if let taskTitle {
            return L10n.format("timer.task.a11y.edit", taskTitle)
        }
        return L10n.string("timer.task.a11y.add")
    }

    private var draftBinding: Binding<String> {
        Binding(
            get: { draft },
            set: { newValue in
                onDraftChange(constrainedDraft(newValue))
            }
        )
    }

    private func constrainedDraft(_ text: String) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        return String(singleLine.prefix(60))
    }

    private func commitEditing(implicit: Bool = false, focusTaskButton: Bool = true) {
        suppressBlurCommit = true
        if focusTaskButton {
            pendingTaskButtonFocus = true
        }
        isFieldFocused = false
        if implicit {
            onCommitImplicit()
        } else {
            onCommit()
        }
        DispatchQueue.main.async {
            suppressBlurCommit = false
        }
    }

    private func beginEditing() {
        pendingTaskButtonFocus = false
        onBeginEdit()
    }

    private func focusTaskButtonAfterCommit() {
        guard pendingTaskButtonFocus else { return }
        // The button is reinserted as the editor goes away. Let the focus
        // engine settle, then claim the row and confirm it holds.
        for delay in [0.0, 0.05, 0.15, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard pendingTaskButtonFocus, !isEditingRow else { return }
                if isTaskButtonFocused {
                    pendingTaskButtonFocus = false
                    return
                }
                isTaskButtonFocused = true
                if delay == 0.3 {
                    pendingTaskButtonFocus = false
                }
            }
        }
    }

    private func cancelEditing() {
        suppressBlurCommit = true
        pendingTaskButtonFocus = true
        isFieldFocused = false
        onCancel()
        DispatchQueue.main.async {
            suppressBlurCommit = false
        }
    }

    private func focusField(at placement: CaretPlacement) {
        DispatchQueue.main.async {
            isFieldFocused = true
            let selector = placement == .start
                ? #selector(NSResponder.moveToBeginningOfDocument(_:))
                : #selector(NSResponder.moveToEndOfDocument(_:))
            for delay in [0.05, 0.2, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    NSApp.sendAction(selector, to: nil, from: nil)
                }
            }
        }
    }

    private func publishPointerRegions(for frame: CGRect) {
        guard let taskPointerRegions else { return }
        guard mode == .editable, isEditing else {
            clearPointerRegions()
            return
        }

        let rowRect = CGRect(
            x: frame.minX,
            y: frame.midY - 14,
            width: frame.width,
            height: 28
        )
        let fieldRect = CGRect(
            x: rowRect.midX - fieldWidth / 2,
            y: rowRect.midY - 8,
            width: fieldWidth,
            height: 16
        )
        let groupWidth = fieldWidth + 21
        let groupLeft = rowRect.midX - groupWidth / 2
        taskPointerRegions.rowRect = rowRect
        taskPointerRegions.fieldRect = fieldRect
        taskPointerRegions.optionsRect = hasOptions
            ? CGRect(x: rowRect.minX, y: rowRect.minY, width: 28, height: 28)
            : .null
        taskPointerRegions.cancelRect = CGRect(
            x: groupLeft + fieldWidth,
            y: rowRect.minY,
            width: 28,
            height: 28
        )
    }

    private func clearPointerRegions() {
        taskPointerRegions?.rowRect = .null
        taskPointerRegions?.fieldRect = .null
        taskPointerRegions?.optionsRect = .null
        taskPointerRegions?.cancelRect = .null
    }

    private enum CaretPlacement {
        case start
        case end
    }
}

struct ReadOnlyTaskLine: View {
    let taskTitle: String?
    let ink: Color

    var body: some View {
        if let taskTitle, !taskTitle.isEmpty {
            Text(taskTitle)
                .font(Typo.sans(12.5))
                .foregroundStyle(ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity)
                .help(taskTitle)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    Text(L10n.format("timer.task.a11y.current", taskTitle))
                )
                .accessibilityValue(Text(taskTitle))
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        }
    }
}

private struct CurrentTaskTextWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
