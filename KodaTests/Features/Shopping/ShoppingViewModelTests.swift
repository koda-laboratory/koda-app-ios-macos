import Foundation
import Testing

@testable import Koda

private actor StubNotificationRepository: NotificationRepository {
    var status: NotificationAuthorization
    private(set) var requests = 0

    init(status: NotificationAuthorization) {
        self.status = status
    }

    func authorization() async -> NotificationAuthorization { status }

    func requestAuthorization() async throws(KodaError) -> Bool {
        requests += 1
        status = .authorized
        return true
    }
}

@MainActor
@Suite("Shopping screen")
struct ShoppingViewModelTests {
    private func makeViewModel(
        _ environment: FeatureEnvironment,
        notifications: StubNotificationRepository = StubNotificationRepository(status: .authorized)
    ) -> ShoppingViewModel {
        ShoppingViewModel(
            useCases: ShoppingViewModel.UseCases(
                observeShoppingList: environment.observeShoppingList,
                observeFrozenItems: environment.observeFrozenItems,
                observeProducts: environment.observeProducts,
                observeRecipeCatalog: environment.observeCatalog,
                observeHousehold: environment.observeHousehold,
                addShoppingEntry: AddShoppingEntryUseCaseImpl(repository: environment.shopping),
                addRecipeToShoppingList: environment.addRecipeToShopping,
                setEntryStatus: SetShoppingEntryStatusUseCaseImpl(repository: environment.shopping),
                setItemStatus: SetShoppingItemStatusUseCaseImpl(repository: environment.shopping),
                removeEntry: RemoveShoppingEntryUseCaseImpl(repository: environment.shopping),
                clearHave: ClearCheckedShoppingEntriesUseCaseImpl(repository: environment.shopping),
                clearList: ClearShoppingListUseCaseImpl(repository: environment.shopping),
                observeCoverages: ObserveShoppingCoveragesUseCaseImpl(repository: environment.shopping),
                observeReviews: ObserveShoppingReviewsUseCaseImpl(repository: environment.shopping),
                markReviewed: MarkShoppingListReviewedUseCaseImpl(
                    repository: environment.shopping,
                    clock: { TestClock.now }
                ),
                loadRecurringProducts: LoadRecurringProductsUseCaseImpl(
                    repository: environment.shopping,
                    clock: { TestClock.now }
                ),
                getNotificationAuthorization: GetNotificationAuthorizationUseCaseImpl(repository: notifications),
                requestNotificationAuthorization: RequestNotificationAuthorizationUseCaseImpl(repository: notifications)
            ),
            clock: { TestClock.now }
        )
    }

    private func layout(_ viewModel: ShoppingViewModel) -> ShoppingLayout {
        viewModel.layout(quantity: { quantity, unit in KodaFormat.quantity(quantity, unit: unit) })
    }

    @Test("Quick add picks the catalog product on an exact name, otherwise free text; suggestions autocomplete")
    func quickAdd() async throws {
        let environment = try await FeatureEnvironment.make()
        try await environment.product("Leche", category: .basics)
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { viewModel.state == .ready && viewModel.products.count == 1 })

        viewModel.quickAddText = "lec"
        #expect(viewModel.suggestions.first == .product(try #require(viewModel.products.first)))
        #expect(viewModel.suggestions.last == .text("lec"))

        viewModel.quickAddText = "leche"
        await viewModel.send(.submitQuickAdd)
        viewModel.quickAddText = "Pilas AAA"
        await viewModel.send(.submitQuickAdd)
        #expect(viewModel.quickAddText.isEmpty)
        #expect(await eventually { viewModel.entries.count == 2 })
        #expect(viewModel.entries.map(\.kind) == [.product, .text])
        #expect(layout(viewModel).looseRows.map(\.isText) == [false, true])
        #expect(viewModel.cycle.shoppingDay.description == "2026-10-23")
    }

    @Test("Rows move between to buy, the freezer and we have it")
    func threeStates() async throws {
        let environment = try await FeatureEnvironment.make()
        try await environment.shopping.addEntry(
            NewShoppingEntry(item: .product(try await environment.product("Alitas").id))
        )
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { layout(viewModel).pendingCount == 1 })
        let row = try #require(layout(viewModel).looseRows.first)

        await viewModel.send(.toggleFrozen(row))
        #expect(await eventually { layout(viewModel).frozenRows.count == 1 })
        #expect(layout(viewModel).pendingCount == 0)

        await viewModel.send(.toggleHave(try #require(layout(viewModel).frozenRows.first)))
        #expect(await eventually { layout(viewModel).looseRows.first?.status == .have })
        #expect(layout(viewModel).checkedCount == 1)
        #expect(layout(viewModel).totalCount == 1)

        await viewModel.send(.clearHave)
        #expect(await eventually { layout(viewModel).isEmpty })
    }

    @Test("Clearing the list removes what is to buy and at home, and keeps the freezer")
    func clearList() async throws {
        let environment = try await FeatureEnvironment.make()
        for name in ["Leche", "Pan", "Alitas"] {
            try await environment.shopping.addEntry(
                NewShoppingEntry(item: .product(try await environment.product(name).id))
            )
        }
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { layout(viewModel).looseRows.count == 3 })
        let rows = layout(viewModel).looseRows
        await viewModel.send(.toggleHave(rows[0]))
        await viewModel.send(.toggleFrozen(rows[2]))
        #expect(await eventually { layout(viewModel).frozenRows.count == 1 })
        // Pending first, then what we have; the frozen one is in the freezer and counts as done.
        #expect(layout(viewModel).looseRows.map(\.status) == [.pending, .have])
        #expect(layout(viewModel).checkedCount == 2)
        #expect(layout(viewModel).totalCount == 3)

        await viewModel.send(.clearList)
        #expect(await eventually { layout(viewModel).looseRows.isEmpty })
        #expect(layout(viewModel).frozenRows.count == 1)
    }

    @Test("The first frozen product explains and asks for notification permission")
    func notificationPermission() async throws {
        let environment = try await FeatureEnvironment.make()
        try await environment.shopping.addEntry(
            NewShoppingEntry(item: .product(try await environment.product("Carrilleras").id))
        )
        let notifications = StubNotificationRepository(status: .notDetermined)
        let viewModel = makeViewModel(environment, notifications: notifications)
        await viewModel.send(.appeared)
        #expect(await eventually { layout(viewModel).pendingCount == 1 })

        await viewModel.send(.toggleFrozen(try #require(layout(viewModel).looseRows.first)))
        #expect(viewModel.presentedSheet == .notificationsExplanation)
        await viewModel.send(.enableNotifications)
        #expect(viewModel.presentedSheet == nil)
        #expect(await notifications.requests == 1)

        // Once decided, freezing again does not ask.
        #expect(await eventually { layout(viewModel).frozenRows.count == 1 })
        await viewModel.send(.toggleFrozen(try #require(layout(viewModel).frozenRows.first)))
        await viewModel.send(.toggleFrozen(try #require(await firstPending(viewModel))))
        #expect(viewModel.presentedSheet == nil)
    }

    private func firstPending(_ viewModel: ShoppingViewModel) async -> ShoppingRow? {
        _ = await eventually { layout(viewModel).pendingCount == 1 }
        return layout(viewModel).looseRows.first { $0.status == .pending }
    }

    @Test("Recipe entries expand and their products change state one by one")
    func recipeEntries() async throws {
        let environment = try await FeatureEnvironment.make()
        let rice = try await environment.product("Arroz")
        let recipe = try await environment.recipe("Arroz a la cubana", products: [rice])
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { viewModel.state == .ready })

        await viewModel.send(.pickSuggestion(.recipe(recipe)))
        #expect(await eventually { layout(viewModel).recipeEntries.count == 1 })
        let entry = try #require(layout(viewModel).recipeEntries.first)
        await viewModel.send(.toggleExpanded(entry.id))
        #expect(viewModel.expandedEntryIDs.contains(entry.id))

        let item = try #require(entry.items.first)
        let row = ShoppingRow(
            source: .item(entryID: entry.id, itemID: item.id),
            title: item.productName,
            quantityText: "",
            status: item.status,
            category: nil,
            storeNames: [],
            isText: false,
            recipeTitle: entry.title
        )
        await viewModel.send(.toggleFrozen(row))
        #expect(await eventually { layout(viewModel).frozenRows.first?.recipeTitle == "Arroz a la cubana" })
    }

    @Test("A recipe added twice keeps both cards, all shared, and each one can be removed")
    func duplicatedRecipe() async throws {
        let environment = try await FeatureEnvironment.make()
        let eggs = try await environment.product("Huevos")
        let rice = try await environment.product("Arroz")
        let recipe = try await environment.recipe("Arroz a la cubana", products: [eggs, rice])
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { viewModel.state == .ready })

        await viewModel.send(.pickSuggestion(.recipe(recipe)))
        await viewModel.send(.pickSuggestion(.recipe(recipe)))
        #expect(await eventually { layout(viewModel).sharedRows.count == 2 })
        let cards = layout(viewModel).recipeEntries
        #expect(cards.count == 2)
        #expect(cards.allSatisfy { $0.items.isEmpty })
        #expect(layout(viewModel).pendingCount == 2)

        let first = try #require(cards.first)
        let row = ShoppingRow(
            source: .entry(first.id),
            title: first.title,
            quantityText: "",
            status: first.status,
            category: nil,
            storeNames: [],
            isText: false,
            recipeTitle: nil
        )
        await viewModel.send(.removeRow(row))
        #expect(await eventually { layout(viewModel).recipeEntries.count == 1 })
        // With one entry left nothing is shared: its products are back in its own card.
        #expect(layout(viewModel).sharedRows.isEmpty)
        #expect(layout(viewModel).recipeEntries.first?.items.count == 2)
    }

    @Test("A product two recipes need shows once and ticking it updates both recipes")
    func sharedProducts() async throws {
        let environment = try await FeatureEnvironment.make()
        let eggs = try await environment.product("Huevos")
        let potatoes = try await environment.product("Patatas")
        let fish = try await environment.product("Merluza")
        let omelette = try await environment.recipe("Tortilla de patata", products: [eggs, potatoes])
        let meatballs = try await environment.recipe("Albóndigas de pescado", products: [eggs, fish])
        let viewModel = makeViewModel(environment)
        await viewModel.send(.appeared)
        #expect(await eventually { viewModel.state == .ready })

        await viewModel.send(.pickSuggestion(.recipe(omelette)))
        await viewModel.send(.pickSuggestion(.recipe(meatballs)))
        #expect(await eventually { layout(viewModel).sharedRows.count == 1 })
        let shared = try #require(layout(viewModel).sharedRows.first)
        #expect(shared.title == "Huevos")
        #expect(shared.recipeTitle == "Tortilla de patata · Albóndigas de pescado")
        #expect(layout(viewModel).recipeEntries.flatMap(\.items).map(\.productName).sorted() == ["Merluza", "Patatas"])
        #expect(layout(viewModel).pendingCount == 3)

        await viewModel.send(.toggleHave(shared))
        #expect(await eventually { layout(viewModel).sharedRows.first?.status == .have })
        let eggItems = viewModel.entries.flatMap(\.items).filter { $0.productID == eggs.id }
        #expect(eggItems.count == 2)
        #expect(eggItems.allSatisfy { $0.status == .have })
        #expect(layout(viewModel).pendingCount == 2)

        // Freezing it keeps the row in the shared card, frozen, and freezes it in both recipes.
        await viewModel.send(.toggleHave(try #require(layout(viewModel).sharedRows.first)))
        #expect(
            await eventually {
                viewModel.entries.flatMap(\.items).filter { $0.productID == eggs.id }.allSatisfy {
                    $0.status == .pending
                }
            }
        )
        await viewModel.send(.toggleFrozen(try #require(layout(viewModel).sharedRows.first)))
        #expect(await eventually { layout(viewModel).sharedRows.first?.status == .frozen })
        #expect(layout(viewModel).sharedRows.count == 1)
        #expect(
            viewModel.entries.flatMap(\.items).filter { $0.productID == eggs.id }.allSatisfy { $0.status == .frozen }
        )
        #expect(!layout(viewModel).recipeEntries.flatMap(\.items).contains { $0.productID == eggs.id })
        // The freezer shows it once, for both recipes, and taking it out unfreezes both.
        let frozenEggs = try #require(layout(viewModel).frozenRows.first { $0.title == "Huevos" })
        #expect(layout(viewModel).frozenRows.filter { $0.title == "Huevos" }.count == 1)
        #expect(frozenEggs.recipeTitle == "Tortilla de patata · Albóndigas de pescado")
        await viewModel.send(.toggleFrozen(frozenEggs))
        #expect(
            await eventually {
                viewModel.entries.flatMap(\.items).filter { $0.productID == eggs.id }.allSatisfy {
                    $0.status == .pending
                }
            }
        )
        #expect(layout(viewModel).frozenRows.isEmpty)
    }
}
