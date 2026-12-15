import SwiftUI

private struct SettingsControlBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = Palette.forScheme(scheme)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        content.background {
            shape.fill(palette.plaque.opacity(0.28))
                .overlay { shape.strokeBorder(palette.brass.opacity(0.42), lineWidth: 1) }
        }
    }
}

extension View {
    func settingsControlBackground() -> some View {
        modifier(SettingsControlBackground())
    }

    func settingsPickerFrame() -> some View {
        frame(width: 172, height: 30)
            .settingsControlBackground()
    }

    func settingsMenuChrome(label: String, value: String, help: String) -> some View {
        menuStyle(.borderlessButton)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .help(help)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityHint(help)
    }
}
