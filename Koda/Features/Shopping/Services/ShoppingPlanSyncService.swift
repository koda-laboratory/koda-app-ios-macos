import Foundation

/// Keeps a generated shopping list in step with the planning: once the list covers some days ("Generar compra"),
/// changing the planning inside them changes the list too, without generating it again.
///
/// It runs only for changes made on this device (the planning use cases call it), never for pulled changes: the
/// device that edits the planning writes the list change and both sync together, so two devices never add the
/// same recipe twice.
protocol ShoppingPlanSyncService: Sendable {
    /// A meal was planned or changed (recipe, servings, day, slot or skipped).
    func mealDidChange(_ entry: MealPlanEntry) async throws(KodaError)
    /// A planned meal was removed.
    func mealWasRemoved(entryID: UUID) async throws(KodaError)
}

final class ShoppingPlanSyncServiceImpl: ShoppingPlanSyncService, Sendable {
    private let shoppingRepository: any ShoppingRepository
    private let recipeRepository: any RecipeRepository
    private let expansionService: any RecipeExpansionService

    init(
        shoppingRepository: any ShoppingRepository,
        recipeRepository: any RecipeRepository,
        expansionService: any RecipeExpansionService
    ) {
        self.shoppingRepository = shoppingRepository
        self.recipeRepository = recipeRepository
        self.expansionService = expansionService
    }

    func mealDidChange(_ entry: MealPlanEntry) async throws(KodaError) {
        let linked = try await shoppingRepository.entry(forMealPlanEntryID: entry.id)
        guard let recipeID = entry.recipeID, !entry.isSkipped, entry.draftID == nil else {
            // A free text ("Comemos fuera") or a skipped meal needs no shopping.
            if let linked { try await remove(linked) }
            return
        }

        if let linked {
            let graph = try await recipeRepository.recipeGraph()
            let servings = entry.servings ?? graph.recipes[recipeID]?.servings
            guard linked.recipeID != recipeID || linked.quantity != servings else { return }
            try await shoppingRepository.replaceRecipeEntry(
                id: linked.id,
                with: try recipeEntry(recipeID: recipeID, servings: entry.servings, mealID: entry.id, in: graph)
            )
            return
        }

        // A new meal only joins the list when the list already covers its day.
        guard try await shoppingRepository.coverages().covers(entry.day) else { return }
        let graph = try await recipeRepository.recipeGraph()
        try await shoppingRepository.addRecipeEntry(
            try recipeEntry(recipeID: recipeID, servings: entry.servings, mealID: entry.id, in: graph)
        )
    }

    func mealWasRemoved(entryID: UUID) async throws(KodaError) {
        guard let linked = try await shoppingRepository.entry(forMealPlanEntryID: entryID) else { return }
        try await remove(linked)
    }

    // MARK: - Private Methods

    /// What is already in the freezer stays on the list with its defrost reminder.
    private func remove(_ entry: ShoppingEntry) async throws(KodaError) {
        guard entry.status != .frozen, entry.frozenItemCount == 0 else { return }
        try await shoppingRepository.removeEntry(id: entry.id)
    }

    private func recipeEntry(
        recipeID: UUID,
        servings: Double?,
        mealID: UUID,
        in graph: RecipeGraph
    ) throws(KodaError) -> NewRecipeShoppingEntry {
        let expansion = try expansionService.expand(recipeID: recipeID, servings: servings, in: graph)
        return NewRecipeShoppingEntry(
            recipeID: recipeID,
            label: expansion.label,
            servings: servings ?? graph.recipes[recipeID]?.servings,
            items: expansion.items.map { item in
                NewRecipeShoppingEntry.Item(productID: item.productID, quantity: item.quantity, unit: item.unit)
            },
            source: .plan,
            mealPlanEntryID: mealID
        )
    }
}
