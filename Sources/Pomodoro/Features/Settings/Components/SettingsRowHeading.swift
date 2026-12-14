import SwiftUI

/// The title/detail stack shared by every Settings row.
struct SettingsRowHeading: View {
    let title: String
    let detail: String

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(Typo.sans(12, weight: "Medium"))
                .foregroundStyle(palette.ink.opacity(0.88))
                .frame(minHeight: Typo.lineHeight(12), alignment: .leading)
            Text(detail)
                .font(Typo.sans(11))
                .foregroundStyle(palette.secondaryText)
                .frame(minHeight: Typo.lineHeight(11), alignment: .leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
