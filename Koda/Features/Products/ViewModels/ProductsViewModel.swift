import Foundation
import Observation

enum ProductsState: Sendable, Equatable {
    case loading
    case ready
}

enum ProductsSheet: Sendable, Equatable, Identifiable {
    case newProduct

    var id: String { "new-product" }
}

enum ProductsIntent: Sendable {
    case appeared
    case newProduct
    case delete(Product)
    /// Long press: straight to the shopping list, without opening the detail.
    case addToShopping(Product)
    case toggleFavorite(Product)
    case dismissSheet
}

/// A list section: the favourites first, then one per category.
struct ProductSection: Sendable, Equatable, Identifiable {
    enum Kind: Sendable, Hashable {
        case favorites
        case category(ProductCategory)
    }

    let kind: Kind
    let products: [Product]

    var id: Kind { kind }
}

/// The product catalog grouped by category with the favourites on top, searchable.
@MainActor
@Observable
final class ProductsViewModel: MVIViewModel {
    /// The use cases the catalog depends on.
    struct UseCases {
        let observeProducts: any ObserveProductsUseCase
        let observeStores: any ObserveStoresUseCase
        let deleteProduct: any DeleteProductUseCase
        let setFavorite: any SetProductFavoriteUseCase
        let addShoppingEntry: any AddShoppingEntryUseCase
    }

    // MARK: - Properties

    private(set) var state = ProductsState.loading
    private(set) var products: [Product] = []
    private(set) var stores: [Store] = []
    var searchText = ""
    var presentedSheet: ProductsSheet?
    var toast: Toast?
    private(set) var feedback: FeedbackEvent?

    @ObservationIgnored private let useCases: UseCases
    @ObservationIgnored private var observations: [Task<Void, Never>]?

    // MARK: - Lifecycle

    init(useCases: UseCases) {
        self.useCases = useCases
    }

    deinit {
        observations?.forEach { $0.cancel() }
    }

    // MARK: - Derived

    /// Matching products: the favourites in their own section on top, the rest grouped by category in category
    /// order.
    var sections: [ProductSection] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let matching = query.isEmpty ? products : products.filter { $0.name.localizedStandardContains(query) }
        let favorites = matching.filter(\.isFavorite)
        let grouped = Dictionary(grouping: matching.filter { !$0.isFavorite }, by: \.category)
        let categories = ProductCategory.allCases.compactMap { category -> ProductSection? in
            guard let items = grouped[category], !items.isEmpty else { return nil }
            return ProductSection(kind: .category(category), products: items)
        }
        return (favorites.isEmpty ? [] : [ProductSection(kind: .favorites, products: favorites)]) + categories
    }

    func storeNames(for product: Product) -> [String] {
        stores.filter { product.storeIDs.contains($0.id) }.map(\.name)
    }

    // MARK: - Intents

    func send(_ intent: ProductsIntent) async {
        switch intent {
        case .appeared:
            startObserving()
        case .newProduct:
            presentedSheet = .newProduct
        case .delete(let product):
            do {
                try await useCases.deleteProduct.execute(id: product.id)
                feedback = FeedbackEvent(.removed)
            } catch {
                toast = .error(error)
            }
        case .addToShopping(let product):
            await addToShopping(product)
        case .toggleFavorite(let product):
            await toggleFavorite(product)
        case .dismissSheet:
            presentedSheet = nil
        }
    }

    // MARK: - Private Methods

    private func startObserving() {
        guard observations == nil else { return }
        let products = useCases.observeProducts.execute()
        let stores = useCases.observeStores.execute()
        observations = [
            Task { [weak self] in
                for await items in products {
                    self?.products = items
                    self?.state = .ready
                }
            },
            Task { [weak self] in
                for await items in stores { self?.stores = items }
            },
        ]
    }

    private func addToShopping(_ product: Product) async {
        do {
            try await useCases.addShoppingEntry.execute(NewShoppingEntry(item: .product(product.id)))
            feedback = FeedbackEvent(.added)
            toast = Toast(messageKey: "product.toast.added-to-shopping")
        } catch {
            toast = .error(error)
        }
    }

    private func toggleFavorite(_ product: Product) async {
        do {
            try await useCases.setFavorite.execute(productID: product.id, isFavorite: !product.isFavorite)
            feedback = FeedbackEvent(product.isFavorite ? .removed : .added)
        } catch {
            toast = .error(error)
        }
    }
}
