import SwiftUI

struct UpdateSettingsButton: View {
    let hasUpdate: Bool
    let isExpanded: Bool
    let language: AppLanguage
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.mutedInk)
                .frame(width: 22, height: 22)
                .overlay(alignment: .topTrailing) {
                    if hasUpdate {
                        Circle()
                            .fill(palette.tomato)
                            .frame(width: 5, height: 5)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hasUpdate
            ? L10n.string("updates.button.value_available")
            : L10n.string("updates.button.label"))
        .accessibilityLabel(L10n.string("updates.button.label"))
        .accessibilityValue(hasUpdate
            ? L10n.string("updates.button.value_available")
            : L10n.string("updates.button.value_none"))
        .accessibilityHint(L10n.string("updates.button.hint"))
        .accessibilityAddTraits(isExpanded ? [.isSelected] : [])
        .id(language)
    }
}
