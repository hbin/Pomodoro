import AppKit
import SwiftUI

/// One "voice menu + preview" sub-row under a SOUND switch. The menu keeps a
/// fixed 140-point width so the preview button does not shift when the
/// selected voice changes.
struct SoundPickerRow<Option: Hashable>: View {
    let title: String
    let detail: String
    let selection: Option
    let selectedName: String
    let options: [Option]
    let name: (Option) -> String
    let isOptionEnabled: (Option) -> Bool
    /// Full menu-item label for a disabled option, for example
    /// "Clock recording — Unavailable in this build".
    let disabledLabel: (Option) -> String?
    /// A muted line below the menu, shown when the stored selection cannot
    /// play in this build.
    let note: String?
    let onSelect: (Option) -> Void
    let onPreview: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var isPreviewHovering = false

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                menu
                previewButton
                Spacer(minLength: 0)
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
                Toggle(
                    isOn: Binding(
                        get: { selection == option },
                        set: { isOn in
                            if isOn, isOptionEnabled(option) {
                                onSelect(option)
                            }
                        }
                    )
                ) {
                    Text(label(for: option))
                }
                .disabled(!isOptionEnabled(option))
            }
        } label: {
            Text(selectedName)
                .font(Typo.sans(11.5, weight: "Medium"))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(palette.ink.opacity(0.84))
        }
        .menuStyle(.borderlessButton)
        .padding(.horizontal, 9)
        .frame(width: 140, height: 28)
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

    private var previewButton: some View {
        Button(action: onPreview) {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.ink.opacity(0.84))
                .frame(width: 28, height: 28)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(palette.plaque.opacity(isPreviewHovering ? 0.4 : 0.28))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    palette.brass.opacity(isPreviewHovering ? 0.6 : 0.42),
                                    lineWidth: 1
                                )
                        }
                }
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isPreviewHovering = $0 }
        .help(L10n.format("settings.sound.preview", selectedName))
        .accessibilityLabel(L10n.format("settings.sound.preview", selectedName))
        .accessibilityHint(L10n.string("settings.sound.preview.hint"))
    }

    private func label(for option: Option) -> String {
        if !isOptionEnabled(option), let text = disabledLabel(option) {
            return text
        }
        return name(option)
    }
}
