import SwiftUI

/// The login hero: the three hanging arcs with the meals of the day written inside their bands, read from top to
/// bottom in the order of the day (breakfast, lunch, dinner). It is wider than tall so the whole hero and the form
/// fit on one screen.
struct LoginArcsHeader: View {
    /// Height / width of the hero.
    static let aspectRatio: CGFloat = 0.92

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let band = width / 2 / 3.15
            let centerX = width / 2
            ZStack(alignment: .top) {
                // Fixed onyx outer band: the label on it is taupe in both modes.
                KodaArcs(colors: [KodaColor.onyx, KodaColor.walnut, KodaColor.taupe], aspectRatio: Self.aspectRatio)
                // The colours belong to the bands; the meals follow the day from the top down.
                label("login.arcs.breakfast", color: KodaColor.walnut, at: CGPoint(x: centerX, y: height - band * 2.75))
                label("login.arcs.lunch", color: KodaColor.cream, at: CGPoint(x: centerX, y: height - band * 1.55))
                label("login.arcs.dinner", color: KodaColor.taupe, at: CGPoint(x: centerX, y: height - band * 0.55))
            }
            .frame(width: width, height: height)
        }
        .aspectRatio(1 / Self.aspectRatio, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func label(_ key: LocalizedStringKey, color: Color, at center: CGPoint) -> some View {
        Text(key)
            .font(.system(.caption, design: .rounded, weight: .heavy))
            .tracking(2)
            .textCase(.uppercase)
            .foregroundStyle(color)
            .position(center)
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Login arcs") {
        LoginArcsHeader()
            .frame(width: 330)
            .kodaPreview()
    }

    #Preview("Login arcs · dark") {
        LoginArcsHeader()
            .frame(width: 330)
            .kodaPreview()
            .preferredColorScheme(.dark)
    }

    #Preview("Login arcs · Mac", traits: .fixedLayout(width: 900, height: 600)) {
        LoginArcsHeader()
            .frame(width: 280)
            .kodaPreview()
    }
#endif
