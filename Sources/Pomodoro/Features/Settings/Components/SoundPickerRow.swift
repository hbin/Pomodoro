import AppKit
import SwiftUI

/// The menu selects a sound or None. Replay leaves the selection unchanged.
struct SoundPickerRow<Option: Hashable>: View {
    let title: String
    let detail: String
    let selection: Option
    let options: [Option]
    let name: (Option) -> String
    let isOptionEnabled: (Option) -> Bool
    let unavailableLabel: String
    let previewLabel: String
    let onPreview: (() -> Void)?
    let onSelect: (Option) -> Void

    private var selectedName: String {
        name(selection)
    }

    private var selectionDetail: String {
        isOptionEnabled(selection) ? detail : unavailableLabel
    }

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        HStack(spacing: 8) {
            SettingsRowHeading(title: title, detail: isOptionEnabled(selection) ? nil : unavailableLabel)
                .help(selectionDetail)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                if let onPreview, isOptionEnabled(selection) {
                    Button(action: onPreview) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.mutedInk)
                            .frame(width: 32, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(previewLabel)
                    .accessibilityValue(selectedName)
                    .help(previewLabel)
                    Rectangle()
                        .fill(palette.brass.opacity(0.42))
                        .frame(width: 1)
                        .accessibilityHidden(true)
                }
                menu
            }
            .settingsPickerFrame()
        }
    }

    private var menu: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    guard isOptionEnabled(option) else { return }
                    onSelect(option)
                } label: {
                    HStack {
                        Text(label(for: option))
                        if selection == option {
                            Spacer(minLength: 12)
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .disabled(!isOptionEnabled(option))
            }
        } label: {
            Text(selectedName)
                .font(Typo.sans(11.5, weight: "Medium"))
                .lineLimit(1)
                .foregroundStyle(palette.ink.opacity(0.84))
        }
        .settingsMenuChrome(label: title, value: selectedName, help: selectionDetail)
    }

    private func label(for option: Option) -> String {
        let text = name(option)
        return isOptionEnabled(option) ? text : text + " — " + unavailableLabel
    }
}
