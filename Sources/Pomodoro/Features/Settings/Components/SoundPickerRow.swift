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
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(Typo.sans(12, weight: "Medium"))
                        .foregroundStyle(palette.ink.opacity(0.88))
                        .frame(minHeight: Typo.lineHeight(12), alignment: .leading)
                    Text(detail)
                        .font(Typo.sans(9.7))
                        .foregroundStyle(palette.mutedInk)
                        .frame(minHeight: Typo.lineHeight(9.7), alignment: .leading)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                menu
            }
            if let note {
                Text(note)
                    .font(Typo.sans(9.7))
                    .foregroundStyle(palette.mutedInk)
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
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.plaque.opacity(0.28))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(palette.brass.opacity(0.42), lineWidth: 1)
                }
        }
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .help(detail)
        .accessibilityLabel(title)
        .accessibilityValue(selectedName)
        .accessibilityHint(detail)
    }

    private func label(for option: Option) -> String {
        let text = name(option)
        return isOptionEnabled(option) ? text : text + " — " + unavailableLabel
    }
}
