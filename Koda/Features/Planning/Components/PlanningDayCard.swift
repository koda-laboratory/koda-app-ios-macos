import SwiftUI

/// One day of the iPhone planning: its slots with their meals (a slot can hold several recipes, each for
/// everybody or for one person), the time and the eaten state.
struct PlanningDayCard: View {
    let day: DayPlan
    let title: String
    let slots: [MealSlot]
    let slotTimes: SlotTimes
    let isEaten: (MealPlanEntry) -> Bool
    /// "Olga" when the meal is for one person; `nil` when it is for everybody.
    var assignee: (MealPlanEntry) -> String? = { _ in nil }
    let onAdd: (MealSlot) -> Void
    let onEdit: (MealPlanEntry) -> Void
    let onRemove: (MealPlanEntry) -> Void
    var onViewRecipe: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.s - 2) {
            Text(verbatim: title)
                .font(KodaTypography.sectionTitle)
                .foregroundStyle(KodaColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                let rows = rowsToShow
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    Group {
                        switch row {
                        case .meal(let entry, let showsSlot, let isLastOfSlot):
                            PlanningMealRow(
                                entry: entry,
                                time: entry.time(using: slotTimes),
                                isEaten: isEaten(entry),
                                showsSlot: showsSlot,
                                assignee: assignee(entry),
                                onEdit: { onEdit(entry) },
                                onRemove: { onRemove(entry) },
                                onAddAnother: isLastOfSlot ? { onAdd(entry.slot) } : nil,
                                onViewRecipe: entry.recipeID.map { id in { onViewRecipe(id) } }
                            )
                        case .empty(let slot):
                            PlanningAddRow(slot: slot) { onAdd(slot) }
                        }
                    }
                    if index < rows.count - 1 {
                        Divider().overlay(KodaColor.chip)
                    }
                }
            }
            .background(KodaColor.surface, in: RoundedRectangle(cornerRadius: KodaRadius.medium, style: .continuous))
            .kodaAnimation(value: rowsToShow.map(\.id))
        }
    }

    private enum Row: Identifiable {
        /// `showsSlot`: the first recipe of a slot carries its label. `isLastOfSlot`: it offers "add another".
        case meal(MealPlanEntry, showsSlot: Bool, isLastOfSlot: Bool)
        case empty(MealSlot)

        var id: String {
            switch self {
            case .meal(let entry, _, _): entry.id.uuidString
            case .empty(let slot): "empty-\(slot.rawValue)"
            }
        }
    }

    /// Planned meals in slot order, and an "Añadir" row for lunch and dinner when they are empty.
    private var rowsToShow: [Row] {
        slots.flatMap { slot -> [Row] in
            let meals = day.meals(in: slot)
            if meals.isEmpty {
                return slot == .lunch || slot == .dinner ? [.empty(slot)] : []
            }
            return meals.enumerated().map { index, entry in
                .meal(entry, showsSlot: index == 0, isLastOfSlot: index == meals.count - 1)
            }
        }
    }
}

/// "COMIDA · Curry de garbanzos · 14:30 · hecha", with "+" to add another recipe to the same meal.
struct PlanningMealRow: View {
    let entry: MealPlanEntry
    let time: LocalTime
    let isEaten: Bool
    var showsSlot = true
    var assignee: String?
    let onEdit: () -> Void
    let onRemove: () -> Void
    var onAddAnother: (() -> Void)?
    var onViewRecipe: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onEdit) {
                SlotRowLayout(isStacked: dynamicTypeSize.isAccessibilitySize) {
                    Text(entry.slot.titleKey)
                        .kodaEyebrow()
                        .frame(
                            width: dynamicTypeSize.isAccessibilitySize ? nil : KodaSize.slotLabelWidth,
                            alignment: .leading
                        )
                        // Further recipes of the same meal keep the column but not the repeated label.
                        .opacity(showsSlot ? 1 : 0)
                        .accessibilityHidden(!showsSlot)
                    VStack(alignment: .leading, spacing: KodaSpacing.xxs) {
                        if entry.isRecipe {
                            Text(verbatim: entry.title)
                                .font(KodaTypography.body.weight(isEaten ? .semibold : .bold))
                                .foregroundStyle(
                                    isEaten || entry.isSkipped ? KodaColor.textSecondary : KodaColor.textPrimary
                                )
                                .strikethrough(isEaten || entry.isSkipped)
                                .multilineTextAlignment(.leading)
                        } else {
                            TagView(text: entry.title)
                        }
                        if let assignee {
                            Label {
                                Text("planning.meal.for \(assignee)")
                            } icon: {
                                Image(systemName: "person.fill")
                            }
                            .font(KodaTypography.caption.weight(.semibold))
                            .foregroundStyle(KodaColor.brandText)
                            .labelStyle(.titleAndIcon)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(trailingKey)
                        .font(KodaTypography.caption.weight(isEaten ? .bold : .semibold))
                        .foregroundStyle(isEaten ? KodaColor.brandText : KodaColor.textSecondary)
                }
                .padding(.leading, KodaSpacing.m)
                .padding(.trailing, onAddAnother == nil ? KodaSpacing.m : KodaSpacing.xs)
                .padding(.vertical, KodaSpacing.s + 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onAddAnother {
                Button(action: onAddAnother) {
                    Image(systemName: "plus.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KodaColor.brandText)
                        .frame(width: KodaSize.hitTarget, height: KodaSize.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("planning.meal.add-another"))
                .accessibilityLabel(Text("planning.meal.add-another"))
                .accessibilityIdentifier("planning-add-another-\(entry.id)")
            }
        }
        .contextMenu {
            if let onViewRecipe {
                Button("planning.meal.view-recipe", systemImage: "book", action: onViewRecipe)
            }
            Button("planning.meal.change", systemImage: "pencil", action: onEdit)
            if let onAddAnother {
                Button("planning.meal.add-another", systemImage: "plus", action: onAddAnother)
            }
            Button("planning.meal.remove", systemImage: "trash", role: .destructive, action: onRemove)
        }
        .accessibilityAction(named: Text("planning.meal.remove"), onRemove)
        .accessibilityIdentifier("planning-meal-\(entry.id)")
    }

    private var trailingKey: LocalizedStringKey {
        if entry.isSkipped { return "planning.meal.skipped \(time.description)" }
        return isEaten ? "planning.meal.eaten \(time.description)" : "planning.meal.time \(time.description)"
    }
}

/// "+ Añadir cena".
struct PlanningAddRow: View {
    let slot: MealSlot
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            SlotRowLayout(isStacked: dynamicTypeSize.isAccessibilitySize) {
                Text(slot.titleKey)
                    .kodaEyebrow()
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? nil : KodaSize.slotLabelWidth,
                        alignment: .leading
                    )
                Text("planning.add-to-slot \(String(localized: slot.titleResource).lowercased())")
                    .font(KodaTypography.subheadline)
                    .foregroundStyle(KodaColor.brandText)
                Spacer()
            }
            .padding(.horizontal, KodaSpacing.m)
            .padding(.vertical, KodaSpacing.s + 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A slot row: the slot label in a fixed column beside the content, stacked above it at accessibility text sizes
/// so neither clips.
struct SlotRowLayout<Content: View>: View {
    let isStacked: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        let layout =
            isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: KodaSpacing.xxs))
            : AnyLayout(HStackLayout(spacing: KodaSpacing.s))
        layout { content() }
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Day card") {
        ScrollView {
            PlanningDayCard(
                day: PlanningPreviewFactory.dayPlan,
                title: "Hoy, jueves 22",
                slots: [.breakfast, .lunch, .dinner],
                slotTimes: .default,
                isEaten: { $0.slot == .breakfast },
                onAdd: { _ in },
                onEdit: { _ in },
                onRemove: { _ in }
            )
            .padding()
        }
        .kodaPreview()
    }

    #Preview("Day card · two recipes per meal") {
        ScrollView {
            PlanningDayCard(
                day: PlanningPreviewFactory.sharedDayPlan,
                title: "Viernes 23",
                slots: [.breakfast, .lunch, .dinner],
                slotTimes: .default,
                isEaten: { _ in false },
                assignee: { $0.assignedTo == PreviewDatabase.uuid(900) ? "Olga" : "Manu" },
                onAdd: { _ in },
                onEdit: { _ in },
                onRemove: { _ in }
            )
            .padding()
        }
        .kodaPreview()
    }

    #Preview("Day card · accessibility size") {
        ScrollView {
            PlanningDayCard(
                day: PlanningPreviewFactory.dayPlan,
                title: "Hoy, jueves 22",
                slots: [.breakfast, .lunch, .dinner],
                slotTimes: .default,
                isEaten: { $0.slot == .breakfast },
                onAdd: { _ in },
                onEdit: { _ in },
                onRemove: { _ in }
            )
            .padding()
        }
        .dynamicTypeSize(.accessibility3)
        .kodaPreview()
    }

    #Preview("Day card · dark") {
        PlanningDayCard(
            day: PlanningPreviewFactory.dayPlan,
            title: "Viernes 23",
            slots: [.breakfast, .lunch, .dinner],
            slotTimes: .default,
            isEaten: { _ in false },
            onAdd: { _ in },
            onEdit: { _ in },
            onRemove: { _ in }
        )
        .padding()
        .kodaPreview()
        .preferredColorScheme(.dark)
    }

    #Preview("Day card · Mac", traits: .fixedLayout(width: 800, height: 400)) {
        PlanningDayCard(
            day: PlanningPreviewFactory.dayPlan,
            title: "Sábado 24",
            slots: MealSlot.allCases,
            slotTimes: .default,
            isEaten: { _ in true },
            onAdd: { _ in },
            onEdit: { _ in },
            onRemove: { _ in }
        )
        .frame(width: 520)
        .kodaPreview()
    }
#endif
