import Foundation
import GRDB

/// The generated list's link with the planning (coverage, swapping a planned recipe) and its per-member review.
extension ShoppingRepositoryImpl {
    // MARK: - Planning link

    func entry(forMealPlanEntryID id: UUID) async throws(KodaError) -> ShoppingEntry? {
        try await database.read { db in
            guard
                let entryID = try String.fetchOne(
                    db,
                    sql: "SELECT id FROM shopping_entries WHERE deleted_at IS NULL AND meal_plan_entry_id = ? LIMIT 1",
                    arguments: [id.lowercasedString]
                )
            else { return nil }
            return try Self.fetchEntries(in: db, onlyID: entryID).first
        }
    }

    @discardableResult
    func replaceRecipeEntry(id: UUID, with input: NewRecipeShoppingEntry) async throws(KodaError) -> ShoppingEntry {
        let writer = writer
        return try await database.write { db in
            let old = try Self.liveEntry(id: id.lowercasedString, in: db)
            let oldItems = try ShoppingEntryItemRecord.live().filter(Column("entry_id") == old.id).fetchAll(db)
            let statusByProduct = Dictionary(oldItems.map { ($0.productId, $0.status) }) { first, _ in first }
            try writer.delete(.shoppingEntries, id: old.id, in: db)

            var record = ShoppingEntryRecord.new(kind: .recipe, position: old.position)
            record.recipeId = input.recipeID.lowercasedString
            record.text = input.label
            record.quantity = input.servings
            record.unit = input.servings == nil ? nil : "servings"
            record.source = input.source.rawValue
            record.mealPlanEntryId = input.mealPlanEntryID?.lowercasedString
            let entry = try writer.save(record, in: db)

            var pendingCount = 0
            for item in input.items {
                var itemRecord = ShoppingEntryItemRecord.new(
                    entryID: entry.id,
                    productID: item.productID.lowercasedString,
                    quantity: item.quantity,
                    unit: item.unit
                )
                // What was already at home for the old recipe still is. A frozen product keeps its own freezer
                // row (the server never drops it with the entry), so it is not carried over as frozen again.
                let have = ShoppingItemStatus.have.rawValue
                if statusByProduct[itemRecord.productId] == have {
                    itemRecord.status = have
                } else {
                    pendingCount += 1
                }
                try writer.save(itemRecord, in: db)
            }
            if !input.items.isEmpty, pendingCount == 0 {
                var done = entry
                done.status = ShoppingItemStatus.have.rawValue
                try writer.save(done, in: db)
            }
            return try Self.fetchEntry(id: entry.id, in: db)
        }
    }

    // MARK: - Coverage

    func observeCoverages() -> AsyncStream<[ShoppingCoverage]> {
        database.observe { db in try Self.fetchCoverages(in: db) }
    }

    func coverages() async throws(KodaError) -> [ShoppingCoverage] {
        try await database.read { db in try Self.fetchCoverages(in: db) }
    }

    func addCoverage(from: LocalDay, through: LocalDay) async throws(KodaError) {
        let writer = writer
        try await database.write { db in
            let existing =
                try ShoppingCoverageRecord.live()
                .filter(Column("from_date") == from.description && Column("to_date") == through.description)
                .fetchCount(db)
            guard existing == 0 else { return }
            try writer.save(
                ShoppingCoverageRecord(
                    id: LocalMutationWriter.newID(),
                    householdId: "",
                    fromDate: from.description,
                    toDate: through.description
                ),
                in: db
            )
        }
    }

    // MARK: - Review

    func observeReviews() -> AsyncStream<[ShoppingReview]> {
        database.observe { db in
            try ShoppingReviewRecord.live().fetchAll(db).compactMap(ShoppingReview.init(record:))
        }
    }

    func markReviewed(signature: String, at date: Date) async throws(KodaError) {
        let writer = writer
        let timestamp = ISO8601Timestamp.string(from: date)
        try await database.write { db in
            let context = try writer.context(db)
            guard let userID = context.userID else {
                throw KodaError(type: .internal, reason: "No signed-in user is cached yet; sign in again.")
            }
            // One row per member, whatever the device: the id derives from the household and the user.
            let id = StableHash.uuid("shopping-review|\(context.householdID)|\(userID)").lowercasedString
            var record =
                try ShoppingReviewRecord.fetchOne(db, key: id)
                ?? ShoppingReviewRecord(
                    id: id,
                    householdId: context.householdID,
                    userId: userID,
                    reviewedAt: timestamp,
                    listSignature: signature
                )
            record.reviewedAt = timestamp
            record.listSignature = signature
            try writer.save(record, in: db)
        }
    }

    func recurringProducts(since: Date, minimumWeeks: Int, limit: Int) async throws(KodaError) -> [RecurringProduct] {
        try await database.read { db in
            // History includes entries already removed from the list (tombstones stay in the local database).
            try Row.fetchAll(
                db,
                sql: """
                    SELECT p.id, p.name, p.emoji, COUNT(DISTINCT strftime('%Y-%W', s.created_at)) AS weeks
                    FROM shopping_entries s
                    JOIN products p ON p.id = s.product_id AND p.deleted_at IS NULL
                    WHERE s.kind = 'product' AND s.created_at >= ?
                      AND NOT EXISTS (
                        SELECT 1 FROM shopping_entries live
                        WHERE live.product_id = s.product_id AND live.deleted_at IS NULL)
                      AND NOT EXISTS (
                        SELECT 1 FROM shopping_entry_items i
                        JOIN shopping_entries parent ON parent.id = i.entry_id AND parent.deleted_at IS NULL
                        WHERE i.product_id = s.product_id AND i.deleted_at IS NULL)
                    GROUP BY p.id
                    HAVING weeks >= ?
                    ORDER BY weeks DESC, MAX(s.created_at) DESC, p.name COLLATE NOCASE
                    LIMIT ?
                    """,
                arguments: [ISO8601Timestamp.string(from: since), minimumWeeks, limit]
            )
            .compactMap { row in
                guard let id = UUID(uuidString: row["id"]) else { return nil }
                return RecurringProduct(productID: id, name: row["name"], emoji: row["emoji"], weeks: row["weeks"])
            }
        }
    }

    // MARK: - Queries

    private static func fetchCoverages(in db: Database) throws -> [ShoppingCoverage] {
        try ShoppingCoverageRecord.live().order(Column("from_date")).fetchAll(db)
            .compactMap(ShoppingCoverage.init(record:))
    }
}

// MARK: - Mapping

extension ShoppingCoverage {
    init?(record: ShoppingCoverageRecord) {
        guard let id = UUID(uuidString: record.id), let from = LocalDay(record.fromDate),
            let through = LocalDay(record.toDate)
        else {
            return nil
        }
        self.init(id: id, from: from, through: through)
    }
}

extension ShoppingReview {
    init?(record: ShoppingReviewRecord) {
        guard let userID = UUID(uuidString: record.userId),
            let reviewedAt = ISO8601Timestamp.date(from: record.reviewedAt)
        else {
            return nil
        }
        self.init(userID: userID, reviewedAt: reviewedAt, listSignature: record.listSignature)
    }
}
