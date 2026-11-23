import SwiftUI

/// "REVISIÓN": every member validates the list on their own. It shows who has reviewed it, warns when the list
/// changed after a review and, before validating, suggests habitual products that are missing.
struct ShoppingReviewCard: View {
    let board: ShoppingReviewBoard
    /// Habitual products that are not on the list ("¿Se os olvida algo?").
    let suggestions: [RecurringProduct]
    let onReview: () -> Void
    let onAddSuggestion: (RecurringProduct) -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("shopping.review.eyebrow").kodaEyebrow()
                Spacer()
                if board.isReviewedByEveryone {
                    Label("shopping.review.all-done", systemImage: "checkmark.seal.fill")
                        .font(KodaTypography.caption.weight(.bold))
                        .foregroundStyle(KodaColor.brandText)
                }
            }

            if board.hasChangesToReview {
                Label("shopping.review.changed", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(KodaTypography.footnote.weight(.semibold))
                    .foregroundStyle(KodaColor.textPrimary)
                    .padding(.horizontal, KodaSpacing.s)
                    .padding(.vertical, KodaSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KodaColor.accentSoft, in: RoundedRectangle(cornerRadius: KodaRadius.small))
                    .accessibilityIdentifier("shopping-review-changed")
            }

            VStack(alignment: .leading, spacing: KodaSpacing.xs) {
                ForEach(board.members) { member in
                    ShoppingReviewMemberRow(member: member, statusText: statusText(member.state))
                }
            }

            if let currentUser = board.currentUser, !currentUser.state.isUpToDate {
                if !suggestions.isEmpty {
                    ShoppingReviewSuggestions(suggestions: suggestions, onAdd: onAddSuggestion)
                }
                Button(action: onReview) {
                    Label(reviewKey(currentUser.state), systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.kodaPill(.outline))
                .accessibilityIdentifier("shopping-review-mark")
            }
        }
        .padding(KodaSpacing.m)
        .kodaCardBackground()
        .accessibilityIdentifier("shopping-review")
    }

    private func reviewKey(_ state: ShoppingReviewState) -> LocalizedStringKey {
        if case .outdated = state { return "shopping.review.mark-again" }
        return "shopping.review.mark"
    }

    private func statusText(_ state: ShoppingReviewState) -> String {
        switch state {
        case .notReviewed:
            String(localized: "shopping.review.status.pending")
        case .reviewed(let date):
            String(localized: "shopping.review.status.reviewed \(time(date))")
        case .outdated(let date):
            String(localized: "shopping.review.status.outdated \(time(date))")
        }
    }

    private func time(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(locale))
    }
}

/// "Olga · revisada el vie 18:40".
private struct ShoppingReviewMemberRow: View {
    let member: ShoppingMemberReview
    let statusText: String

    var body: some View {
        HStack(spacing: KodaSpacing.s - 2) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .frame(width: KodaSpacing.l)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(KodaTypography.subheadline.weight(.bold))
                .foregroundStyle(KodaColor.textPrimary)
            Spacer(minLength: KodaSpacing.xs)
            Text(verbatim: statusText)
                .font(KodaTypography.caption.weight(.semibold))
                .foregroundStyle(member.state.isUpToDate ? KodaColor.brandText : KodaColor.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private var name: String {
        let label = member.member.shortLabel
        let base = label.isEmpty ? String(localized: "shopping.review.member.unknown") : label
        return member.isCurrentUser ? String(localized: "shopping.review.member.you \(base)") : base
    }

    private var systemImage: String {
        switch member.state {
        case .notReviewed: "circle"
        case .reviewed: "checkmark.circle.fill"
        case .outdated: "exclamationmark.circle"
        }
    }

    private var tint: Color {
        switch member.state {
        case .notReviewed: KodaColor.textSecondary
        case .reviewed: KodaColor.brand
        case .outdated: KodaColor.taupe
        }
    }
}

/// "¿SE OS OLVIDA ALGO?" with one chip per habitual product; tapping a chip adds it to the list.
private struct ShoppingReviewSuggestions: View {
    let suggestions: [RecurringProduct]
    let onAdd: (RecurringProduct) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.xs) {
            Text("shopping.review.suggestions.title")
                .font(KodaTypography.footnote.weight(.semibold))
                .foregroundStyle(KodaColor.textSecondary)
            FlowLayout(spacing: KodaSpacing.xs) {
                ForEach(suggestions) { product in
                    Button {
                        onAdd(product)
                    } label: {
                        Label {
                            Text(verbatim: [product.emoji, product.name].compactMap { $0 }.joined(separator: " "))
                        } icon: {
                            Image(systemName: "plus")
                        }
                        .font(KodaTypography.footnote.weight(.semibold))
                        .foregroundStyle(KodaColor.textPrimary)
                        .padding(.horizontal, KodaSpacing.s)
                        .frame(minHeight: KodaSize.chipHeight)
                        .background(KodaColor.chip, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("shopping.review.suggestions.add \(product.name)"))
                    .accessibilityIdentifier("shopping-suggestion-\(product.productID)")
                }
            }
        }
        .accessibilityIdentifier("shopping-review-suggestions")
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Review · nobody yet") {
        ShoppingReviewCard(
            board: ShoppingPreviewFactory.reviewBoard(mine: nil, theirs: nil),
            suggestions: ShoppingPreviewFactory.recurringProducts,
            onReview: {},
            onAddSuggestion: { _ in }
        )
        .padding()
        .kodaPreview()
    }

    #Preview("Review · changed after a review") {
        ShoppingReviewCard(
            board: ShoppingPreviewFactory.reviewBoard(mine: "old", theirs: "current"),
            suggestions: [],
            onReview: {},
            onAddSuggestion: { _ in }
        )
        .padding()
        .kodaPreview()
    }

    #Preview("Review · everyone · dark") {
        ShoppingReviewCard(
            board: ShoppingPreviewFactory.reviewBoard(mine: "current", theirs: "current"),
            suggestions: [],
            onReview: {},
            onAddSuggestion: { _ in }
        )
        .padding()
        .kodaPreview()
        .preferredColorScheme(.dark)
    }

    #Preview("Review · Mac", traits: .fixedLayout(width: 700, height: 360)) {
        ShoppingReviewCard(
            board: ShoppingPreviewFactory.reviewBoard(mine: nil, theirs: "current"),
            suggestions: ShoppingPreviewFactory.recurringProducts,
            onReview: {},
            onAddSuggestion: { _ in }
        )
        .padding()
        .kodaPreview()
    }
#endif
