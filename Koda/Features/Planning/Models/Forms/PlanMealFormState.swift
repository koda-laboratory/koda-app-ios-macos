import Foundation

/// The plan-meal sheet: when, which slot, one or several recipes or a free text, who it is for, an optional own
/// time and servings.
struct PlanMealFormState: FormState {
    enum Kind: String, Sendable, CaseIterable {
        case recipe
        case text
    }

    var day: LocalDay
    var slot: MealSlot
    var kind: Kind = .recipe
    /// The chosen recipes, in the order they were picked. A new meal can take several; an edited one has one.
    var recipeIDs: [UUID] = []
    /// The member the meal is for; `nil` = everybody at home.
    var assignedTo: UUID?
    var freeText = ""
    var usesCustomTime = false
    var time = SlotTimes.default.dinner
    var servings: Double = 2

    var trimmedText: String { freeText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isValid: Bool {
        switch kind {
        case .recipe: !recipeIDs.isEmpty
        case .text: !trimmedText.isEmpty
        }
    }

    var scheduledTime: LocalTime? { usesCustomTime ? time : nil }
}
