import SwiftUI

/// Keep the second line for information that needs attention.
struct SettingsRowHeading: View {
    let title: String
    var detail: String? = nil

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(Typo.sans(12, weight: "Medium"))
                .foregroundStyle(palette.ink.opacity(0.88))
                .frame(minHeight: Typo.lineHeight(12), alignment: .leading)
            if let detail {
                Text(detail)
                    .font(Typo.sans(11))
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
