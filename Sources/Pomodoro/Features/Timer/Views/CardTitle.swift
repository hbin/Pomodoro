import SwiftUI

/// The card's display title, shared by the timer and completion screens.
struct CardTitle: View {
    let text: String

    @Environment(\.colorScheme) private var scheme

    private var palette: Palette { Palette.forScheme(scheme) }

    var body: some View {
        Text(text)
            .font(Typo.serif(34))
            .foregroundStyle(palette.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.68)
            .frame(height: Typo.lineHeight(34), alignment: .center)
            .padding(.top, 18)
    }
}
