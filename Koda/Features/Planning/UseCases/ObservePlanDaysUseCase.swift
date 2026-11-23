import Foundation

/// The planned meals of a run of consecutive days, one `DayPlan` per day (empty days included), for the
/// continuous planning timeline.
protocol ObservePlanDaysUseCase: Sendable {
    func execute(from: LocalDay, through: LocalDay) -> AsyncStream<[DayPlan]>
}

final class ObservePlanDaysUseCaseImpl: ObservePlanDaysUseCase, Sendable {
    private let repository: any PlanningRepository

    init(repository: any PlanningRepository) {
        self.repository = repository
    }

    func execute(from: LocalDay, through: LocalDay) -> AsyncStream<[DayPlan]> {
        repository.observeEntries(from: from, through: through)
            .mapStream { DayPlan.days(in: from...through, entries: $0) }
    }
}

extension DayPlan {
    /// One plan per day of `range`, in order, with the meals of each day sorted by slot and position.
    static func days(in range: ClosedRange<LocalDay>, entries: [MealPlanEntry]) -> [DayPlan] {
        let byDay = Dictionary(grouping: entries, by: \.day)
        return LocalDay.days(in: range).map { day in
            DayPlan(day: day, meals: MealPlanEntry.ordered(byDay[day] ?? []))
        }
    }
}

extension Household {
    func member(_ userID: UUID?) -> HouseholdMember? {
        guard let userID else { return nil }
        return members.first { $0.userID == userID }
    }
}

extension HouseholdMember {
    /// "🐻 Manu", or the name alone.
    var shortLabel: String {
        [avatarEmoji, displayName].compactMap { $0 }.joined(separator: " ")
    }
}
