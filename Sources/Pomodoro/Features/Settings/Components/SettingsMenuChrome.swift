import SwiftUI

/// The compact plaque menu used by Settings rows.
private struct SettingsMenuChrome: ViewModifier {
    let label: String
    let value: String
    let help: String

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    func body(content: Content) -> some View {
        content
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
            .help(help)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityHint(help)
    }
}

extension View {
    func settingsMenuChrome(label: String, value: String, help: String) -> some View {
        modifier(SettingsMenuChrome(label: label, value: value, help: help))
    }
}
