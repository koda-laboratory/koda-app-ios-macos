import Foundation
import GRDB
import Testing

@testable import Koda

@MainActor
@Suite("Shopping list follows the planning, review and habitual products")
struct ShoppingPlanSyncTests {
    private func generate(_ environment: FeatureEnvironment) async -> GenerateShoppingViewModel {
        let viewModel = GenerateShoppingViewModel(
            loadCandidates: environment.loadCandidates,
            addRecipeToShoppingList: environment.addRecipeToShopping,
            recordCoverage: environment.recordCoverage,
            observeHousehold: environment.observeHousehold,
            clock: { TestClock.now }
        )
        await viewModel.send(.appeared)
        await viewModel.send(.add)
        return viewModel
    }

    private func entries(_ environment: FeatureEnvironment) async throws -> [ShoppingEntry] {
        try #require(await firstValue(environment.observeShoppingList.execute())).entries
    }

    /// Thursday 22: the Friday cycle covers Saturday 24 → Friday 30.
    @Test("Once generated, planning a meal inside the covered days adds it; outside, it does not")
    func addsInsideCoverage() async throws {
        let environment = try await FeatureEnvironment.make()
        let rice = try await environment.product("Arroz")
        let eggs = try await environment.product("Huevos")
        let paella = try await environment.recipe("Paella", products: [rice])
        let tortilla = try await environment.recipe("Tortilla", products: [eggs])
        let saturday = TestClock.thursday.adding(days: 2)

        // Nothing was generated yet: planning does not touch the list.
        try await environment.planMeal.execute(NewMealPlanEntry(day: saturday, slot: .lunch, recipeID: paella.id))
        #expect(try await entries(environment).isEmpty)

        let generated = await generate(environment)
        #expect(generated.state == .completed(added: 1))
        let coverages = try await environment.shopping.coverages()
        #expect(coverages.map(\.from.description) == ["2026-10-24"])
        #expect(coverages.map(\.through.description) == ["2026-10-30"])

        let sunday = try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday.adding(days: 1), slot: .dinner, recipeID: tortilla.id, servings: 4)
        )
        try await environment.planMeal.execute(
            NewMealPlanEntry(day: TestClock.thursday, slot: .dinner, recipeID: tortilla.id)
        )
        try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday.adding(days: 2), slot: .lunch, freeText: "Comemos fuera")
        )

        let list = try await entries(environment)
        #expect(list.count == 2)
        let added = try #require(list.first { $0.mealPlanEntryID == sunday.id })
        #expect(added.recipeID == tortilla.id)
        #expect(added.source == .plan)
        #expect(added.quantity == 4)
        #expect(added.items.map(\.productID) == [eggs.id])
    }

    @Test("Changing the recipe of a planned meal swaps its shopping entry and keeps what was already at home")
    func swapsRecipe() async throws {
        let environment = try await FeatureEnvironment.make()
        let rice = try await environment.product("Arroz")
        let chicken = try await environment.product("Pollo")
        let paella = try await environment.recipe("Paella", products: [rice])
        let curry = try await environment.recipe("Curry", products: [rice, chicken])
        let saturday = TestClock.thursday.adding(days: 2)
        let meal = try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday, slot: .lunch, recipeID: paella.id)
        )
        _ = await generate(environment)
        let original = try #require(try await entries(environment).first)
        try await environment.shopping.setItemStatus(id: try #require(original.items.first).id, status: .have)

        // Moving the meal to another slot keeps the entry as it is.
        var update = MealPlanEntryUpdate(day: saturday, slot: .dinner, recipeID: paella.id)
        try await environment.updatePlannedMeal.execute(entryID: meal.id, update)
        #expect(try await entries(environment).map(\.id) == [original.id])

        update.recipeID = curry.id
        try await environment.updatePlannedMeal.execute(entryID: meal.id, update)
        let swapped = try #require(try await entries(environment).first)
        #expect(try await entries(environment).count == 1)
        #expect(swapped.id != original.id)
        #expect(swapped.recipeID == curry.id)
        #expect(swapped.mealPlanEntryID == meal.id)
        #expect(swapped.position == original.position)
        #expect(swapped.items.first { $0.productID == rice.id }?.status == .have)
        #expect(swapped.items.first { $0.productID == chicken.id }?.status == .pending)

        // More servings is a different shopping too.
        update.servings = 6
        try await environment.updatePlannedMeal.execute(entryID: meal.id, update)
        #expect(try await entries(environment).first?.quantity == 6)
    }

    @Test("Removing a meal or turning it into free text takes its recipe off the list; the freezer stays")
    func removesFromList() async throws {
        let environment = try await FeatureEnvironment.make()
        let rice = try await environment.product("Arroz")
        let eggs = try await environment.product("Huevos")
        let fish = try await environment.product("Merluza")
        let paella = try await environment.recipe("Paella", products: [rice])
        let tortilla = try await environment.recipe("Tortilla", products: [eggs])
        let hake = try await environment.recipe("Merluza en salsa", products: [fish])
        let saturday = TestClock.thursday.adding(days: 2)
        let first = try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday, slot: .lunch, recipeID: paella.id)
        )
        let second = try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday, slot: .dinner, recipeID: tortilla.id)
        )
        let third = try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday.adding(days: 1), slot: .lunch, recipeID: hake.id)
        )
        _ = await generate(environment)
        #expect(try await entries(environment).count == 3)

        try await environment.removePlannedMeal.execute(entryID: first.id)
        #expect(try await entries(environment).compactMap(\.mealPlanEntryID) == [second.id, third.id])

        try await environment.updatePlannedMeal.execute(
            entryID: second.id,
            MealPlanEntryUpdate(day: saturday, slot: .dinner, recipeID: nil, freeText: "Cenamos fuera")
        )
        #expect(try await entries(environment).compactMap(\.mealPlanEntryID) == [third.id])

        // The fish is already in the freezer: removing the meal keeps it on the list with its reminder.
        let frozen = try #require(try await entries(environment).first?.items.first)
        try await environment.shopping.setItemStatus(id: frozen.id, status: .frozen)
        try await environment.removePlannedMeal.execute(entryID: third.id)
        #expect(try await entries(environment).compactMap(\.mealPlanEntryID) == [third.id])

        // "Vaciar lista" ends the coverage: a new meal in those days is not added until the next generation.
        try await environment.shopping.removeAllEntries()
        #expect(try await environment.shopping.coverages().isEmpty)
        try await environment.planMeal.execute(
            NewMealPlanEntry(day: saturday.adding(days: 2), slot: .lunch, recipeID: paella.id)
        )
        #expect(try await entries(environment).compactMap(\.recipeID) == [hake.id])
    }

    @Test("A review is one synced row per member and goes out of date when the list changes")
    func review() async throws {
        let environment = try await FeatureEnvironment.make()
        let myID = try #require(UUID(uuidString: TestDatabase.userID))
        let other = UUID()
        let members = [
            HouseholdMember(userID: myID, role: .owner, displayName: "Manu", avatarEmoji: nil),
            HouseholdMember(userID: other, role: .member, displayName: "Olga", avatarEmoji: nil),
        ]
        let milk = try await environment.shopping.addEntry(NewShoppingEntry(item: .text("Leche")))
        let markReviewed = MarkShoppingListReviewedUseCaseImpl(repository: environment.shopping) { TestClock.now }

        await #expect(throws: KodaError.self) { try await markReviewed.execute(list: ShoppingList(entries: [])) }

        var list = ShoppingList(entries: try await entries(environment))
        try await markReviewed.execute(list: list)
        try await markReviewed.execute(list: list)
        #expect(try await TestDatabase.count("shopping_reviews", in: environment.database) == 1)
        let reviews = try #require(await firstValue(environment.shopping.observeReviews()))
        #expect(reviews.map(\.userID) == [myID])
        #expect(reviews.first?.reviewedAt == TestClock.now)
        let mutation = try #require(try await environment.outbox().last { $0.tableName == "shopping_reviews" })
        #expect(TestDatabase.fields(of: mutation)["user_id"] as? String == TestDatabase.userID)
        #expect(TestDatabase.fields(of: mutation)["list_signature"] as? String == list.contentSignature)

        var board = ShoppingReviewBoard(
            members: members,
            currentUserID: myID,
            reviews: reviews,
            listSignature: list.contentSignature
        )
        #expect(board.currentUser?.state == .reviewed(date: TestClock.now))
        #expect(board.members.last?.state == .notReviewed)
        #expect(!board.hasChangesToReview)
        #expect(!board.isReviewedByEveryone)

        // Ticking a product is not a change to review; adding one is.
        try await environment.shopping.setEntryStatus(id: milk.id, status: .have)
        #expect(ShoppingList(entries: try await entries(environment)).contentSignature == list.contentSignature)
        try await environment.shopping.addEntry(NewShoppingEntry(item: .text("Pan")))
        list = ShoppingList(entries: try await entries(environment))
        board = ShoppingReviewBoard(
            members: members,
            currentUserID: myID,
            reviews: reviews,
            listSignature: list.contentSignature
        )
        #expect(board.currentUser?.state == .outdated(reviewedAt: TestClock.now))
        #expect(board.hasChangesToReview)
    }

    @Test("Products added to the list in several weeks are suggested while they are not on it")
    func recurringProducts() async throws {
        let environment = try await FeatureEnvironment.make()
        let bananas = try await environment.product("Plátanos")
        let salt = try await environment.product("Sal")
        let loadRecurring = LoadRecurringProductsUseCaseImpl(repository: environment.shopping) { TestClock.now }

        // Bananas were bought in three different weeks, salt once; both lists were emptied afterwards.
        for (product, daysAgo) in [(bananas, 3), (bananas, 10), (bananas, 17), (salt, 10)] {
            let entry = try await environment.shopping.addEntry(NewShoppingEntry(item: .product(product.id)))
            try await environment.shopping.removeEntry(id: entry.id)
            let createdAt = ISO8601Timestamp.string(from: TestClock.now.addingTimeInterval(-Double(daysAgo) * 86_400))
            try await environment.database.writer.write { db in
                try db.execute(
                    sql: "UPDATE shopping_entries SET created_at = ? WHERE id = ?",
                    arguments: [createdAt, entry.id.uuidString.lowercased()]
                )
            }
        }

        let suggested = try await loadRecurring.execute()
        #expect(suggested.map(\.productID) == [bananas.id])
        #expect(suggested.first?.weeks == 3)

        // The person decides: once added, it is no longer an oversight.
        try await environment.shopping.addEntry(NewShoppingEntry(item: .product(bananas.id)))
        #expect(try await loadRecurring.execute().isEmpty)
    }

    @Test("The forgotten recipe of the day rotates and skips what is already planned")
    func suggestionOfTheDay() {
        func item(_ name: String, eatenDaysAgo: Int) -> RecipeCatalogItem {
            RecipeCatalogItem(
                recipe: Recipe(
                    id: UUID(),
                    name: name,
                    mealTypes: [.dinner],
                    nutrients: [],
                    timeMinutes: nil,
                    servings: 2,
                    steps: [],
                    notes: nil,
                    imagePath: nil,
                    imageSource: nil,
                    emoji: nil,
                    isFavorite: false
                ),
                ingredientNames: [],
                stats: RecipeStats(timesEaten: 1, lastEatenOn: TestClock.thursday.adding(days: -eatenDaysAgo))
            )
        }
        let catalog = [
            item("Gazpacho", eatenDaysAgo: 120), item("Ramen", eatenDaysAgo: 60), item("Paella", eatenDaysAgo: 30),
            item("Ayer", eatenDaysAgo: 1),
        ]
        let week = (0..<6).compactMap { offset in
            RecipeSuggestions.suggestionOfTheDay(catalog, today: TestClock.thursday.adding(days: offset))?.recipe.name
        }
        // Every forgotten recipe gets its day; the one eaten yesterday is never suggested.
        #expect(Set(week) == ["Gazpacho", "Ramen", "Paella"])
        #expect(week[0] != week[1])
        #expect(Array(week.prefix(3)) == Array(week.suffix(3)))

        let gazpacho = catalog[0].recipe.id
        let withoutGazpacho = (0..<6).compactMap { offset in
            RecipeSuggestions.suggestionOfTheDay(
                catalog,
                today: TestClock.thursday.adding(days: offset),
                excluding: [gazpacho]
            )?.recipe.name
        }
        #expect(Set(withoutGazpacho) == ["Ramen", "Paella"])
        #expect(RecipeSuggestions.suggestionOfTheDay([catalog[3]], today: TestClock.thursday) == nil)
    }

    @Test("A reviewed shopping list notification opens the list")
    func reviewNotification() {
        #expect(KodaNotification.tab(for: ["koda": ["kind": "shopping_review"]]) == .shopping)
        #expect(KodaNotification.tab(for: ["koda": ["kind": "defrost"]]) == nil)
        #expect(KodaNotification.route(for: ["koda": ["kind": "shopping_review"]]) == nil)
    }
}
