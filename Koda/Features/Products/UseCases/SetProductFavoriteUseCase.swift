import Foundation

protocol SetProductFavoriteUseCase: Sendable {
    func execute(productID: UUID, isFavorite: Bool) async throws(KodaError)
}

final class SetProductFavoriteUseCaseImpl: SetProductFavoriteUseCase, Sendable {
    private let repository: any ProductRepository

    init(repository: any ProductRepository) {
        self.repository = repository
    }

    func execute(productID: UUID, isFavorite: Bool) async throws(KodaError) {
        try await repository.setFavorite(productID: productID, isFavorite: isFavorite)
    }
}
