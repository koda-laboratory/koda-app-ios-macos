import Foundation
import Observation

enum PlanningState: Sendable, Equatable {
    case loading
    case ready
}

enum PlanningDraftActionState: Sendable, Equatable {
    case idle
    case discarding(UUID)
}

enum PlanningSheet: Sendable, Equatable, Identifiable {
    case planMeal(PlanMealRequest)
    case generateShopping

    var id: String {
        switch self {
        case .planMeal(let request): "plan-\(request.id)"
        case .generateShopping: "generate-shopping"
        }
    }
}

enum PlanningIntent: Sendable {
    case appeared
    case tick
    case previousWeek
    case nextWeek
    case goToToday
    case selectDay(LocalDay)
    case addMeal(LocalDay, MealSlot)
    case editMeal(MealPlanEntry)
    case removeMeal(MealPlanEntry)
    /// Drag and drop between cells (Mac grid) or "Mover a…".
    case moveMeal(entryID: UUID, day: LocalDay, slot: MealSlot)
    case generateShopping
    /// "Generar compra" finished: confirm it and say the list now follows the planning.
    case shoppingGenerated(added: Int)
    case discardDraft(MealPlanDraft)
    case dismissSheet
}

/// Planning: a continuous run of days on the iPhone (the day strip and the day list move together, day by day) and
/// the week grid (Monday–Sunday) on the Mac, with drafts, moving meals and "Generar compra".
@MainActor
@Observable
final class PlanningViewModel: MVIViewModel {
    // MARK: - Properties

    private(set) var state = PlanningState.loading
    private(set) var draftAction = PlanningDraftActionState.idle
    private(set) var week: WeekPlan?
    private(set) var weekStart: LocalDay
    /// The days the timeline shows; it grows as the selection approaches either end.
    private(set) var timelineRange: ClosedRange<LocalDay>
    /// Planned meals of the timeline days that have any.
    private(set) var timelineMeals: [LocalDay: [MealPlanEntry]] = [:]
    private(set) var drafts: [MealPlanDraft] = []
    private(set) var household: HouseholdContext?
    private(set) var now: Date
    var selectedDay: LocalDay
    var presentedSheet: PlanningSheet?
    var toast: Toast?
    private(set) var feedback: FeedbackEvent?

    /// The use cases Planning depends on.
    struct UseCases {
        let observeWeekPlan: any ObserveWeekPlanUseCase
        let observePlanDays: any ObservePlanDaysUseCase
        let observePendingDrafts: any ObservePendingDraftsUseCase
        let observeHousehold: any ObserveHouseholdUseCase
        let updatePlannedMeal: any UpdatePlannedMealUseCase
        let removePlannedMeal: any RemovePlannedMealUseCase
        let discardDraft: any DiscardDraftUseCase
    }

    @ObservationIgnored private let useCases: UseCases
    @ObservationIgnored private let clock: @Sendable () -> Date
    @ObservationIgnored private var observations: [Task<Void, Never>]?
    @ObservationIgnored private var weekObservation: Task<Void, Never>?
    @ObservationIgnored private var timelineObservation: Task<Void, Never>?

    /// Days shown before today when the screen opens, and how far ahead.
    private static let timelinePast = 28
    private static let timelineFuture = 84
    /// The timeline grows by this much once the selection is this close to an end.
    private static let timelineStep = 56
    private static let timelineMargin = 14

    // MARK: - Lifecycle

    init(useCases: UseCases, clock: @escaping @Sendable () -> Date = { .now }) {
        self.useCases = useCases
        self.clock = clock
        let now = clock()
        let today = LocalDay.today(now: now)
        self.now = now
        self.weekStart = today.startOfWeek
        self.selectedDay = today
        self.timelineRange = today.adding(days: -Self.timelinePast)...today.adding(days: Self.timelineFuture)
    }

    deinit {
        observations?.forEach { $0.cancel() }
        weekObservation?.cancel()
        timelineObservation?.cancel()
    }

    // MARK: - Derived

    var timeZone: TimeZone { household?.household.timeZone ?? .household }
    var today: LocalDay { LocalDay.today(in: timeZone, now: now) }
    var slotTimes: SlotTimes { household?.household.settings.slotTimes ?? .default }
    var shoppingCycle: ShoppingCycle {
        ShoppingCycle(today: today, shoppingWeekday: household?.household.settings.shoppingWeekday ?? 5)
    }

    /// Every day of the timeline, in order, with its meals (empty days included, so any day can be scrolled to).
    var timelineDays: [DayPlan] {
        LocalDay.days(in: timelineRange).map { DayPlan(day: $0, meals: timelineMeals[$0] ?? []) }
    }

    /// The member a meal is for, when it is not for everybody.
    func assignee(of entry: MealPlanEntry) -> HouseholdMember? {
        household?.household.member(entry.assignedTo)
    }

    /// Slots shown as rows: breakfast, lunch and dinner, plus snack when the week has one.
    var visibleSlots: [MealSlot] {
        let hasSnack = week?.days.contains { !$0.meals(in: .snack).isEmpty } ?? false
        return hasSnack ? MealSlot.allCases : [.breakfast, .lunch, .dinner]
    }

    func isEaten(_ entry: MealPlanEntry) -> Bool {
        entry.isEaten(now: now, slotTimes: slotTimes, timeZone: timeZone)
    }

    /// The first meal from now on that is not eaten yet ("AHORA TOCA" in the Mac grid).
    var nextEntryID: UUID? {
        let upcoming = (week?.days ?? []).flatMap(\.meals).filter { $0.isRecipe && !$0.isSkipped && !isEaten($0) }
        return upcoming.min { lhs, rhs in
            lhs.time(using: slotTimes).date(on: lhs.day, in: timeZone)
                < rhs.time(using: slotTimes).date(on: rhs.day, in: timeZone)
        }?.id
    }

    // MARK: - Intents

    func send(_ intent: PlanningIntent) async {
        switch intent {
        case .appeared:
            startObserving()
        case .tick:
            now = clock()
        case .previousWeek:
            select(selectedDay.adding(days: -7))
        case .nextWeek:
            select(selectedDay.adding(days: 7))
        case .goToToday:
            select(today)
        case .selectDay(let day):
            select(day)
        case .addMeal(let day, let slot):
            presentedSheet = .planMeal(.new(day: day, slot: slot, recipeID: nil))
        case .editMeal(let entry):
            presentedSheet = .planMeal(.edit(entry))
        case .removeMeal(let entry):
            await remove(entry)
        case .moveMeal(let entryID, let day, let slot):
            await move(entryID: entryID, to: day, slot: slot)
        case .generateShopping:
            presentedSheet = .generateShopping
        case .shoppingGenerated(let added):
            if added > 0 { toast = Toast(messageKey: "generate.toast.done") }
        case .discardDraft(let draft):
            await discard(draft)
        case .dismissSheet:
            presentedSheet = nil
        }
    }

    // MARK: - Private Methods

    private func startObserving() {
        guard observations == nil else { return }
        let drafts = useCases.observePendingDrafts.execute()
        let households = useCases.observeHousehold.execute()
        observations = [
            Task { [weak self] in
                for await pending in drafts { self?.drafts = pending }
            },
            Task { [weak self] in
                for await household in households { self?.household = household }
            },
        ]
        observeWeek()
        observeTimeline()
    }

    /// Selects a day: the week of the Mac grid follows it and the timeline grows when it gets close to an end.
    private func select(_ day: LocalDay) {
        selectedDay = day
        let start = day.startOfWeek
        if start != weekStart {
            weekStart = start
            if weekObservation != nil { observeWeek() }
        }
        extendTimeline(around: day)
    }

    private func extendTimeline(around day: LocalDay) {
        var lower = timelineRange.lowerBound
        var upper = timelineRange.upperBound
        if day < lower.adding(days: Self.timelineMargin) {
            lower = min(lower, day).adding(days: -Self.timelineStep)
        }
        if day > upper.adding(days: -Self.timelineMargin) {
            upper = max(upper, day).adding(days: Self.timelineStep)
        }
        guard lower != timelineRange.lowerBound || upper != timelineRange.upperBound else { return }
        timelineRange = lower...upper
        if timelineObservation != nil { observeTimeline() }
    }

    private func observeTimeline() {
        timelineObservation?.cancel()
        let stream = useCases.observePlanDays.execute(from: timelineRange.lowerBound, through: timelineRange.upperBound)
        timelineObservation = Task { [weak self] in
            for await days in stream {
                self?.timelineMeals = Dictionary(
                    uniqueKeysWithValues: days.filter { !$0.meals.isEmpty }.map { ($0.day, $0.meals) }
                )
            }
        }
    }

    private func observeWeek() {
        weekObservation?.cancel()
        let stream = useCases.observeWeekPlan.execute(containing: weekStart)
        weekObservation = Task { [weak self] in
            for await week in stream {
                self?.week = week
                self?.state = .ready
            }
        }
    }

    private func remove(_ entry: MealPlanEntry) async {
        do {
            try await useCases.removePlannedMeal.execute(entryID: entry.id)
            feedback = FeedbackEvent(.removed)
        } catch {
            toast = .error(error)
        }
    }

    private func move(entryID: UUID, to day: LocalDay, slot: MealSlot) async {
        guard let entry = week?.days.flatMap(\.meals).first(where: { $0.id == entryID }) else { return }
        guard entry.day != day || entry.slot != slot else { return }
        do {
            try await useCases.updatePlannedMeal.execute(
                entryID: entryID,
                MealPlanEntryUpdate(
                    day: day,
                    slot: slot,
                    recipeID: entry.recipeID,
                    freeText: entry.freeText,
                    servings: entry.servings,
                    scheduledTime: entry.scheduledTime,
                    assignedTo: entry.assignedTo
                )
            )
        } catch {
            toast = .error(error)
        }
    }

    private func discard(_ draft: MealPlanDraft) async {
        guard draftAction == .idle else { return }
        draftAction = .discarding(draft.id)
        do {
            try await useCases.discardDraft.execute(draftID: draft.id)
            feedback = FeedbackEvent(.removed)
            toast = Toast(messageKey: "planning.draft.discarded")
        } catch {
            toast = .error(error)
        }
        draftAction = .idle
    }
}
