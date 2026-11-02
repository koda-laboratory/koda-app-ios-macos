import SwiftUI

/// "COMPRADO · 12 de 20" with a read-only bar: how far the shopping has gone.
struct ShoppingProgressCard: View {
    let checkedCount: Int
    let totalCount: Int

    private var fraction: Double {
        totalCount == 0 ? 0 : min(Double(checkedCount) / Double(totalCount), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("shopping.progress.eyebrow").kodaEyebrow()
                Spacer()
                Text("shopping.progress.count \(checkedCount) \(totalCount)")
                    .font(KodaTypography.subheadline.weight(.bold))
                    .foregroundStyle(KodaColor.textPrimary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(KodaColor.chip)
                    Capsule()
                        .fill(KodaColor.brand)
                        .frame(width: proxy.size.width * fraction)
                }
            }
            .frame(height: KodaSpacing.xs)
        }
        .padding(KodaSpacing.m)
        .kodaCardBackground()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("shopping.progress.eyebrow"))
        .accessibilityValue(Text("shopping.progress.count \(checkedCount) \(totalCount)"))
        .accessibilityIdentifier("shopping-progress")
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Progress") {
        VStack(spacing: KodaSpacing.m) {
            ShoppingProgressCard(checkedCount: 0, totalCount: 14)
            ShoppingProgressCard(checkedCount: 9, totalCount: 14)
            ShoppingProgressCard(checkedCount: 14, totalCount: 14)
        }
        .padding()
        .kodaPreview()
    }

    #Preview("Progress · dark") {
        ShoppingProgressCard(checkedCount: 5, totalCount: 12)
            .padding()
            .kodaPreview()
            .preferredColorScheme(.dark)
    }

    #Preview("Progress · Mac", traits: .fixedLayout(width: 700, height: 200)) {
        ShoppingProgressCard(checkedCount: 5, totalCount: 12)
            .frame(width: 480)
            .padding()
            .kodaPreview()
    }
#endif
