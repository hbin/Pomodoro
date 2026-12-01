import AppKit
import SwiftUI

struct CurrentTaskLine: View {
    let mode: CurrentTaskRowMode
    let taskTitle: String?
    let isEditing: Bool
    let draft: String
    let accent: Color
    let onBeginEdit: () -> Void
    let onDraftChange: (String) -> Void
    let onCommit: () -> Void
    let onCancel: () -> Void
    let onClear: () -> Void

    @Environment(\.colorScheme) private var scheme
    @FocusState private var isFieldFocused: Bool
    @FocusState private var isClearFocused: Bool
    @State private var measuredTextWidth: CGFloat = 0
    @State private var suppressBlurCommit = false

    private var palette: Palette { Palette.forScheme(scheme) }
    private var placeholder: String { L10n.string("timer.task.placeholder") }
    private var isEditingRow: Bool { mode == .editable && isEditing }
    private var fieldWidth: CGFloat {
        min(max(measuredTextWidth + 6, 120), 279)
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
                readOnlyRow
            case .editable:
                editableRow
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
    }

    private var hiddenRow: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var readOnlyRow: some View {
        if let taskTitle, !taskTitle.isEmpty {
            Text(taskTitle)
                .font(Typo.sans(12.5))
                .foregroundStyle(palette.ink)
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

    @ViewBuilder
    private var editableRow: some View {
        if isEditingRow {
            editor
        } else {
            taskButton
        }
    }

    private var taskButton: some View {
        Button(action: onBeginEdit) {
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
            .onSubmit(commitEditing)
            .onExitCommand(perform: cancelEditing)
            .onKeyPress(.escape) {
                cancelEditing()
                return .handled
            }
            .onKeyPress(.tab) {
                suppressBlurCommit = true
                isClearFocused = true
                DispatchQueue.main.async {
                    suppressBlurCommit = false
                }
                return .handled
            }
            .onChange(of: isFieldFocused) { _, focused in
                guard !focused, !suppressBlurCommit else { return }
                onCommit()
            }
            .onAppear {
                focusField(at: .end)
            }
            .accessibilityLabel(Text(editorAccessibilityLabel))
            .accessibilityValue(Text(draft))
            .help(editingText)

            Button(action: clearDraft) {
                Color.clear
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: 28, height: 28)
            .offset(x: fieldWidth)
            .focused($isClearFocused)
            .accessibilityLabel(Text(L10n.string("timer.task.a11y.clear")))
            .help(L10n.string("timer.task.a11y.clear"))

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
                focusField(at: .end)
            } else {
                isFieldFocused = false
                isClearFocused = false
            }
        }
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

    private func commitEditing() {
        suppressBlurCommit = true
        isFieldFocused = false
        onCommit()
        DispatchQueue.main.async {
            suppressBlurCommit = false
        }
    }

    private func cancelEditing() {
        suppressBlurCommit = true
        isFieldFocused = false
        onCancel()
        DispatchQueue.main.async {
            suppressBlurCommit = false
        }
    }

    private func clearDraft() {
        suppressBlurCommit = true
        onClear()
        focusField(at: .start)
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

    private enum CaretPlacement {
        case start
        case end
    }
}

private struct CurrentTaskTextWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
