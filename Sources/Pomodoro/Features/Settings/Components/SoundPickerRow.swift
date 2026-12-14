import AppKit
import SwiftUI

/// One SOUND row: title and detail on the left, a single voice menu on the
/// right. r3 removed the separate switch and preview button; the menu is the
/// on/off control (None) and choosing a voice previews it once.
struct SoundPickerRow<Option: Hashable>: View {
    let title: String
    let detail: String
    let selection: Option
    let options: [Option]
    let name: (Option) -> String
    let isOptionEnabled: (Option) -> Bool
    /// Localized notice for a voice this build cannot play. Used as the
    /// menu-item suffix and, when the stored selection is one of them, as the
    /// muted line below the row.
    let unavailableLabel: String
    let onSelect: (Option) -> Void

    private var selectedName: String {
        name(selection)
    }

    private var note: String? {
        isOptionEnabled(selection) ? nil : unavailableLabel
    }

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 12) {
                SettingsRowHeading(title: title, detail: detail)
                Spacer(minLength: 8)
                menu
            }
            if let note {
                Text(note)
                    .font(Typo.sans(11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
        .settingsMenuChrome(label: title, value: selectedName, help: detail)
    }

    private func label(for option: Option) -> String {
        let text = name(option)
        return isOptionEnabled(option) ? text : text + " — " + unavailableLabel
    }
}
