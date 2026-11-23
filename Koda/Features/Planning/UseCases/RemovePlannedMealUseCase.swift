import Foundation

protocol RemovePlannedMealUseCase: Sendable {
    func execute(entryID: UUID) async throws(KodaError)
}

final class RemovePlannedMealUseCaseImpl: RemovePlannedMealUseCase, Sendable {
    private let repository: any PlanningRepository
    private let shoppingSync: (any ShoppingPlanSyncService)?

    init(repository: any PlanningRepository, shoppingSync: (any ShoppingPlanSyncService)? = nil) {
        self.repository = repository
        self.shoppingSync = shoppingSync
    }

    func execute(entryID: UUID) async throws(KodaError) {
        try await repository.removeEntry(id: entryID)
        // Its recipe leaves a generated shopping list too.
        try? await shoppingSync?.mealWasRemoved(entryID: entryID)
    }
}
