import Foundation

/// The planning range a generated shopping list covers. While it is live, the list follows the planning inside it:
/// a meal added, changed or removed in those days updates the list.
struct ShoppingCoverage: Sendable, Equatable, Identifiable {
    let id: UUID
    let from: LocalDay
    let through: LocalDay

    func contains(_ day: LocalDay) -> Bool {
        (from...through).contains(day)
    }
}

extension [ShoppingCoverage] {
    /// The whole span the list covers ("del sáb 28 al vie 4"), or `nil` when nothing was generated.
    var span: ClosedRange<LocalDay>? {
        guard let from = map(\.from).min(), let through = map(\.through).max() else { return nil }
        return from...through
    }

    func covers(_ day: LocalDay) -> Bool {
        contains { $0.contains(day) }
    }
}

/// A member's review of the shopping list: when, and the signature of the list they saw.
struct ShoppingReview: Sendable, Equatable, Identifiable {
    let userID: UUID
    let reviewedAt: Date
    let listSignature: String

    var id: UUID { userID }
}

/// Where a member's review stands against the current list.
enum ShoppingReviewState: Sendable, Equatable {
    case notReviewed
    /// Reviewed, and the list is still the one they saw.
    case reviewed(date: Date)
    /// Reviewed, but the list changed afterwards.
    case outdated(reviewedAt: Date)

    var isUpToDate: Bool {
        if case .reviewed = self { true } else { false }
    }
}

/// One member's line in the review card ("Olga · revisada a las 18:40").
struct ShoppingMemberReview: Sendable, Equatable, Identifiable {
    let member: HouseholdMember
    let isCurrentUser: Bool
    let state: ShoppingReviewState

    var id: UUID { member.userID }
}

/// The collaborative review of the list: every member validates on their own and sees the others.
struct ShoppingReviewBoard: Sendable, Equatable {
    let members: [ShoppingMemberReview]

    init(members: [HouseholdMember], currentUserID: UUID?, reviews: [ShoppingReview], listSignature: String) {
        let byUser = Dictionary(reviews.map { ($0.userID, $0) }) { lhs, rhs in
            lhs.reviewedAt >= rhs.reviewedAt ? lhs : rhs
        }
        self.members = members.map { member in
            let state: ShoppingReviewState
            if let review = byUser[member.userID] {
                state =
                    review.listSignature == listSignature
                    ? .reviewed(date: review.reviewedAt) : .outdated(reviewedAt: review.reviewedAt)
            } else {
                state = .notReviewed
            }
            return ShoppingMemberReview(member: member, isCurrentUser: member.userID == currentUserID, state: state)
        }
        // The signed-in member first, then by name.
        .sorted { lhs, rhs in
            if lhs.isCurrentUser != rhs.isCurrentUser { return lhs.isCurrentUser }
            return (lhs.member.displayName ?? "") < (rhs.member.displayName ?? "")
        }
    }

    var currentUser: ShoppingMemberReview? { members.first(where: \.isCurrentUser) }
    /// Somebody reviewed a list that has changed since: there are changes to review.
    var hasChangesToReview: Bool {
        members.contains { if case .outdated = $0.state { true } else { false } }
    }
    var isReviewedByEveryone: Bool { !members.isEmpty && members.allSatisfy(\.state.isUpToDate) }
}

/// A product the household adds to the list most weeks and that is not on it now ("¿Se os olvidan los plátanos?").
struct RecurringProduct: Sendable, Equatable, Identifiable {
    let productID: UUID
    let name: String
    let emoji: String?
    /// Different weeks it was added in.
    let weeks: Int

    var id: UUID { productID }
}

extension ShoppingList {
    /// What the list asks to buy, as a short stable signature: the entries, their quantities and the products of
    /// each recipe. Ticking a product does not change it; adding, removing or changing one does.
    var contentSignature: String {
        var parts: [String] = []
        for entry in entries {
            parts.append(Self.part(entry.id, entry.quantity, entry.unit, entry.kind == .text ? entry.title : nil))
            for item in entry.items {
                parts.append(Self.part(item.id, item.quantity, item.unit, nil))
            }
        }
        return StableHash.hex(parts.sorted().joined(separator: "\n"))
    }

    private static func part(_ id: UUID, _ quantity: Double?, _ unit: String?, _ text: String?) -> String {
        let amount = quantity.map { String(format: "%.3f", $0) } ?? ""
        return "\(id.uuidString.lowercased())|\(amount)|\(unit ?? "")|\(text ?? "")"
    }
}

/// FNV-1a: a hash that gives the same value on every device and launch (unlike `Hasher`).
enum StableHash {
    static func value(_ string: String, seed: UInt64 = 0xcbf2_9ce4_8422_2325) -> UInt64 {
        var hash = seed
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    static func hex(_ string: String) -> String {
        String(format: "%016llx%016llx", value(string), value(string, seed: 0x8422_2325_cbf2_9ce4))
    }

    /// A UUID derived from a name: the same name always gives the same id.
    static func uuid(_ name: String) -> UUID {
        let digest = hex(name)
        let characters = Array(digest)
        let groups = [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(characters[$0]) }
        return UUID(uuidString: groups.joined(separator: "-")) ?? UUID()
    }
}
