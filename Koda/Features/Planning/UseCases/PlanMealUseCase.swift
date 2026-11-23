import Foundation

/// Plans a recipe (or a free-text meal) on a day and slot.
protocol PlanMealUseCase: Sendable {
    @discardableResult
    func execute(_ input: NewMealPlanEntry) async throws(KodaError) -> MealPlanEntry
}

final class PlanMealUseCaseImpl: PlanMealUseCase, Sendable {
    private let repository: any PlanningRepository
    private let shoppingSync: (any ShoppingPlanSyncService)?

    init(repository: any PlanningRepository, shoppingSync: (any ShoppingPlanSyncService)? = nil) {
        self.repository = repository
        self.shoppingSync = shoppingSync
    }

    @discardableResult
    func execute(_ input: NewMealPlanEntry) async throws(KodaError) -> MealPlanEntry {
        var normalized = input
        normalized.freeText = input.freeText?.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.freeText?.isEmpty == true { normalized.freeText = nil }
        guard normalized.recipeID != nil || normalized.freeText != nil else {
            throw KodaError(type: .badRequest, reason: "A planned meal needs a recipe or a text.")
        }
        if let servings = normalized.servings, servings <= 0 {
            throw KodaError(type: .badRequest, reason: "Servings must be positive.")
        }
        let entry = try await repository.planMeal(normalized)
        // The meal is planned whatever happens to the list: a list that could not follow is not an error here.
        try? await shoppingSync?.mealDidChange(entry)
        return entry
    }
}
