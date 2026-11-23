import SwiftUI

/// Shopping previews over the seeded in-memory database, and sample rows for components.
@MainActor
enum ShoppingPreviewFactory {
    static func makeShoppingView(container: DependencyContainer = PreviewContainer.populated) -> some View {
        AppTabNavigationStack(tab: .shopping) {
            ShoppingView(viewModel: Assembly.makeShoppingViewModel(container: container))
        }
        .environment(AppRouter(selectedTab: .shopping))
    }

    static func makeGenerateShoppingViewModel(
        container: DependencyContainer = PreviewContainer.populated
    ) -> GenerateShoppingViewModel {
        Assembly.makeGenerateShoppingViewModel(container: container)
    }

    static let rows: [ShoppingRow] = [
        row(1, "Leche", .pending),
        row(2, "Huevos", .have),
        row(3, "Alitas de pollo", .frozen),
    ]

    static let recipeEntry = ShoppingEntry(
        id: PreviewDatabase.uuid(850),
        kind: .recipe,
        productID: nil,
        recipeID: PreviewDatabase.uuid(204),
        title: "Arroz a la cubana",
        emoji: nil,
        category: nil,
        quantity: 2,
        unit: "servings",
        status: .pending,
        source: .plan,
        position: 0,
        mealPlanEntryID: nil,
        items: []
    )

    static let recurringProducts = [
        RecurringProduct(productID: PreviewDatabase.uuid(860), name: "Plátanos", emoji: "🍌", weeks: 5),
        RecurringProduct(productID: PreviewDatabase.uuid(861), name: "Leche de avena", emoji: nil, weeks: 4),
        RecurringProduct(productID: PreviewDatabase.uuid(862), name: "Huevos", emoji: "🥚", weeks: 3),
    ]

    /// A review board of two members; a signature of `"current"` is an up-to-date review, any other is outdated.
    static func reviewBoard(mine: String?, theirs: String?) -> ShoppingReviewBoard {
        let myID = PreviewDatabase.uuid(900)
        let other = PreviewDatabase.uuid(901)
        let reviewedAt = Date(timeIntervalSince1970: 1_795_000_000)
        let reviews = [(myID, mine), (other, theirs)].compactMap { userID, signature in
            signature.map { ShoppingReview(userID: userID, reviewedAt: reviewedAt, listSignature: $0) }
        }
        return ShoppingReviewBoard(
            members: [
                HouseholdMember(userID: myID, role: .owner, displayName: "Manu", avatarEmoji: "🐻"),
                HouseholdMember(userID: other, role: .member, displayName: "Olga", avatarEmoji: "🦊"),
            ],
            currentUserID: myID,
            reviews: reviews,
            listSignature: "current"
        )
    }

    private static func row(_ index: Int, _ title: String, _ status: ShoppingItemStatus) -> ShoppingRow {
        ShoppingRow(
            source: .entry(PreviewDatabase.uuid(index)),
            title: title,
            quantityText: "1 kg",
            status: status,
            category: .food,
            storeNames: ["Mercadona"],
            isText: false,
            recipeTitle: nil
        )
    }
}
