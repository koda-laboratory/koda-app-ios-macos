import Foundation

/// The planning ranges the generated list covers ("Cubre del sáb 28 al vie 4").
protocol ObserveShoppingCoveragesUseCase: Sendable {
    func execute() -> AsyncStream<[ShoppingCoverage]>
}

final class ObserveShoppingCoveragesUseCaseImpl: ObserveShoppingCoveragesUseCase, Sendable {
    private let repository: any ShoppingRepository

    init(repository: any ShoppingRepository) {
        self.repository = repository
    }

    func execute() -> AsyncStream<[ShoppingCoverage]> {
        repository.observeCoverages()
    }
}

/// "Generar compra" covered these days: from now on the list follows the planning inside them.
protocol RecordShoppingCoverageUseCase: Sendable {
    func execute(from: LocalDay, through: LocalDay) async throws(KodaError)
}

final class RecordShoppingCoverageUseCaseImpl: RecordShoppingCoverageUseCase, Sendable {
    private let repository: any ShoppingRepository

    init(repository: any ShoppingRepository) {
        self.repository = repository
    }

    func execute(from: LocalDay, through: LocalDay) async throws(KodaError) {
        guard from <= through else {
            throw KodaError(type: .badRequest, reason: "A shopping coverage cannot end before it starts.")
        }
        try await repository.addCoverage(from: from, through: through)
    }
}

/// Every member's review of the list.
protocol ObserveShoppingReviewsUseCase: Sendable {
    func execute() -> AsyncStream<[ShoppingReview]>
}

final class ObserveShoppingReviewsUseCaseImpl: ObserveShoppingReviewsUseCase, Sendable {
    private let repository: any ShoppingRepository

    init(repository: any ShoppingRepository) {
        self.repository = repository
    }

    func execute() -> AsyncStream<[ShoppingReview]> {
        repository.observeReviews()
    }
}

/// "Marcar como revisada": the signed-in member validates the list as it is now. The other members are notified
/// by the server once the review syncs.
protocol MarkShoppingListReviewedUseCase: Sendable {
    func execute(list: ShoppingList) async throws(KodaError)
}

final class MarkShoppingListReviewedUseCaseImpl: MarkShoppingListReviewedUseCase, Sendable {
    private let repository: any ShoppingRepository
    private let clock: @Sendable () -> Date

    init(repository: any ShoppingRepository, clock: @escaping @Sendable () -> Date = { .now }) {
        self.repository = repository
        self.clock = clock
    }

    func execute(list: ShoppingList) async throws(KodaError) {
        guard !list.isEmpty else {
            throw KodaError(type: .badRequest, reason: "An empty shopping list cannot be reviewed.")
        }
        try await repository.markReviewed(signature: list.contentSignature, at: clock())
    }
}

/// Possible oversights before validating: products the household adds most weeks that are not on the list now.
protocol LoadRecurringProductsUseCase: Sendable {
    func execute() async throws(KodaError) -> [RecurringProduct]
}

final class LoadRecurringProductsUseCaseImpl: LoadRecurringProductsUseCase, Sendable {
    /// How far back the habit is measured.
    static let historyDays = 56
    /// A product is a habit once it was added in this many different weeks.
    static let minimumWeeks = 2
    static let limit = 6

    private let repository: any ShoppingRepository
    private let clock: @Sendable () -> Date

    init(repository: any ShoppingRepository, clock: @escaping @Sendable () -> Date = { .now }) {
        self.repository = repository
        self.clock = clock
    }

    func execute() async throws(KodaError) -> [RecurringProduct] {
        let since = clock().addingTimeInterval(-Double(Self.historyDays) * 86_400)
        return try await repository.recurringProducts(
            since: since,
            minimumWeeks: Self.minimumWeeks,
            limit: Self.limit
        )
    }
}
