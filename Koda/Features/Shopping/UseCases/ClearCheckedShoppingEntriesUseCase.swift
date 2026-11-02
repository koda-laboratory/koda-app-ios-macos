import Foundation

/// "Vaciar comprados".
protocol ClearCheckedShoppingEntriesUseCase: Sendable {
    @discardableResult
    func execute() async throws(KodaError) -> Int
}

final class ClearCheckedShoppingEntriesUseCaseImpl: ClearCheckedShoppingEntriesUseCase, Sendable {
    private let repository: any ShoppingRepository

    init(repository: any ShoppingRepository) {
        self.repository = repository
    }

    @discardableResult
    func execute() async throws(KodaError) -> Int {
        try await repository.removeCheckedEntries()
    }
}

/// "Vaciar lista": the shopping is done, start over (the freezer stays).
protocol ClearShoppingListUseCase: Sendable {
    @discardableResult
    func execute() async throws(KodaError) -> Int
}

final class ClearShoppingListUseCaseImpl: ClearShoppingListUseCase, Sendable {
    private let repository: any ShoppingRepository

    init(repository: any ShoppingRepository) {
        self.repository = repository
    }

    @discardableResult
    func execute() async throws(KodaError) -> Int {
        try await repository.removeAllEntries()
    }
}
