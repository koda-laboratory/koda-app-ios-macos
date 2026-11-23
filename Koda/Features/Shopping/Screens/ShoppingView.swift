import SwiftUI

/// Compra (approved mockup `Shopping`): one continuous list with three states per product.
struct ShoppingView: View {
    @State private var viewModel: ShoppingViewModel
    @Environment(AppRouter.self) private var router
    @Environment(\.locale) private var locale
    @FocusState private var isQuickAddFocused: Bool
    @State private var isSharedExpanded = true
    @State private var isLooseExpanded = true
    @State private var isConfirmingClear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(viewModel: ShoppingViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        let layout = viewModel.layout(quantity: { KodaFormat.quantity($0, unit: $1, locale: locale) })
        ScrollView {
            // The progress stays pinned to the top while the list scrolls under it.
            LazyVStack(alignment: .leading, spacing: KodaSpacing.m, pinnedViews: [.sectionHeaders]) {
                ScreenHeader(
                    subtitle: String(localized: "shopping.pending \(layout.pendingCount)"),
                    title: String(localized: "tab.shopping")
                ) {
                    if !layout.isEmpty {
                        ClearListButton { isConfirmingClear = true }
                            // On the button, so the dialog points at it (a popover on iOS 26).
                            .confirmationDialog(
                                Text("shopping.clear-list.title"),
                                isPresented: $isConfirmingClear,
                                titleVisibility: .visible
                            ) {
                                Button("shopping.clear-list.confirm", role: .destructive) {
                                    Task { await viewModel.send(.clearList) }
                                }
                                Button("common.cancel", role: .cancel) {}
                            } message: {
                                Text("shopping.clear-list.message")
                            }
                    }
                }
                ShoppingCycleCard(
                    title: cycleTitle,
                    subtitle: cycleSubtitle,
                    systemImage: viewModel.coveredDays == nil ? "calendar" : "arrow.triangle.2.circlepath"
                ) {
                    router.selectedTab = .planning
                }

                if let board = viewModel.reviewBoard {
                    ShoppingReviewCard(
                        board: board,
                        suggestions: viewModel.recurringProducts,
                        onReview: { Task { await viewModel.send(.markReviewed) } },
                        onAddSuggestion: { product in Task { await viewModel.send(.addRecurringProduct(product)) } }
                    )
                }

                Section {
                    ShoppingQuickAdd(viewModel: viewModel, focus: $isQuickAddFocused)

                    if viewModel.state == .ready, layout.isEmpty {
                        EmptyStateView(titleKey: "shopping.empty.title", messageKey: "shopping.empty.message")
                    }

                    if !layout.sharedRows.isEmpty {
                        ShoppingRecipeEntryCard(
                            title: String(localized: "shopping.shared.title"),
                            subtitle: String(
                                localized:
                                    "shopping.recipe.left \(layout.sharedRows.filter { $0.status == .pending }.count)"
                            ),
                            systemImage: "square.stack",
                            isExpanded: isSharedExpanded,
                            rows: layout.sharedRows,
                            showsRecipes: true,
                            onToggleExpanded: {
                                withAnimation(KodaMotion.animation(KodaMotion.disclosure, reduceMotion: reduceMotion)) {
                                    isSharedExpanded.toggle()
                                }
                            },
                            onToggleHave: { row in Task { await viewModel.send(.toggleHave(row)) } },
                            onToggleFrozen: { row in Task { await viewModel.send(.toggleFrozen(row)) } }
                        )
                        .accessibilityIdentifier("shopping-shared")
                    }

                    ForEach(layout.recipeEntries) { entry in
                        ShoppingRecipeEntryCard(
                            title: entry.title,
                            subtitle: recipeSubtitle(entry),
                            isExpanded: viewModel.expandedEntryIDs.contains(entry.id),
                            rows: recipeRows(entry, layout: layout),
                            onToggleExpanded: { Task { await viewModel.send(.toggleExpanded(entry.id)) } },
                            onToggleHave: { row in Task { await viewModel.send(.toggleHave(row)) } },
                            onToggleFrozen: { row in Task { await viewModel.send(.toggleFrozen(row)) } },
                            onRemove: {
                                let row = ShoppingRow(
                                    source: .entry(entry.id),
                                    title: entry.title,
                                    quantityText: "",
                                    status: entry.status,
                                    category: nil,
                                    storeNames: [],
                                    isText: false,
                                    recipeTitle: nil
                                )
                                Task { await viewModel.send(.removeRow(row)) }
                            }
                        )
                        .accessibilityIdentifier("shopping-recipe-\(entry.id)")
                    }

                    if !layout.looseRows.isEmpty {
                        ShoppingRecipeEntryCard(
                            title: String(localized: "shopping.loose.title"),
                            subtitle: String(
                                localized:
                                    "shopping.recipe.left \(layout.looseRows.filter { $0.status == .pending }.count)"
                            ),
                            systemImage: "basket",
                            isExpanded: isLooseExpanded,
                            rows: layout.looseRows,
                            onToggleExpanded: {
                                withAnimation(KodaMotion.animation(KodaMotion.disclosure, reduceMotion: reduceMotion)) {
                                    isLooseExpanded.toggle()
                                }
                            },
                            onToggleHave: { row in Task { await viewModel.send(.toggleHave(row)) } },
                            onToggleFrozen: { row in Task { await viewModel.send(.toggleFrozen(row)) } },
                            rowMeta: { meta(for: $0) },
                            onRemoveRow: { row in Task { await viewModel.send(.removeRow(row)) } }
                        )
                        .accessibilityIdentifier("shopping-loose")
                    }

                    if !layout.frozenRows.isEmpty {
                        ShoppingFrozenSection(rows: layout.frozenRows, viewModel: viewModel, slotTimes: slotTimes)
                    }

                    if !layout.haveRows.isEmpty {
                        VStack(alignment: .leading, spacing: KodaSpacing.xs) {
                            ListLabel(
                                text: String(localized: "shopping.have.title \(layout.haveRows.count)").uppercased(
                                    with: locale
                                ),
                                actionKey: "shopping.clear-have"
                            ) {
                                Task { await viewModel.send(.clearHave) }
                            }
                            ShoppingRowsCard(rows: layout.haveRows, viewModel: viewModel, dimmed: true) { _ in "" }
                        }
                    }
                } header: {
                    if layout.totalCount > 0 {
                        ShoppingProgressCard(checkedCount: layout.checkedCount, totalCount: layout.totalCount)
                            .padding(.vertical, KodaSpacing.xs)
                            // Covers the rows scrolling underneath once pinned.
                            .background(KodaColor.background)
                    }
                }
            }
            .padding(.horizontal, KodaSpacing.l - 4)
            .padding(.top, KodaSpacing.s)
            .padding(.bottom, KodaSpacing.xl * 3)
            .frame(maxWidth: KodaSize.readableWidth)
            .frame(maxWidth: .infinity)
            // A checked product slides into "Ya lo tenemos"; added and removed rows fade in and out.
            .kodaAnimation(value: layout)
        }
        // The status bar stays solid, so nothing shows above the pinned progress.
        .overlay(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .background(KodaColor.background.ignoresSafeArea(edges: .top))
        }
        .background(KodaColor.background)
        .feedbackHaptic(viewModel.feedback)
        .navigationTitle(Text("tab.shopping"))
        .platformHidesNavigationBar()
        .dismissKeyboard()
        .keyboardMargin()
        .toast($viewModel.toast)
        .sheet(item: $viewModel.presentedSheet) { _ in
            NotificationsExplanationSheet(
                onEnable: { Task { await viewModel.send(.enableNotifications) } },
                onLater: { Task { await viewModel.send(.dismissSheet) } }
            )
        }
        .task { await viewModel.send(.appeared) }
        .onChange(of: router.pendingAction, initial: true) {
            if router.consume(.addToShopping) {
                isQuickAddFocused = true
            }
        }
    }

    private var slotTimes: SlotTimes { viewModel.household?.household.settings.slotTimes ?? .default }

    /// Once the shopping was generated, the card says which days it covers and that it follows the planning.
    private var cycleTitle: String {
        if let covered = viewModel.coveredDays {
            return String(
                localized:
                    "shopping.coverage.title \(KodaFormat.shortDay(covered.lowerBound, locale: locale)) \(KodaFormat.shortDay(covered.upperBound, locale: locale))"
            )
        }
        return String(
            localized: "shopping.cycle.title \(KodaFormat.weekdayAndDay(viewModel.cycle.shoppingDay, locale: locale))"
        )
    }

    private var cycleSubtitle: String {
        if viewModel.coveredDays != nil { return String(localized: "shopping.coverage.subtitle") }
        return String(
            localized:
                "shopping.cycle.subtitle \(KodaFormat.shortDay(viewModel.cycle.from, locale: locale)) \(KodaFormat.shortDay(viewModel.cycle.through, locale: locale))"
        )
    }

    private func meta(for row: ShoppingRow) -> String {
        KodaFormat.joined([
            row.isText ? String(localized: "shopping.free-text") : row.quantityText, row.storeNames.first,
        ])
    }

    private func recipeRows(_ entry: ShoppingEntry, layout: ShoppingLayout) -> [ShoppingRow] {
        entry.items.map { item in
            ShoppingRow(
                source: .item(entryID: entry.id, itemID: item.id),
                title: item.productName,
                quantityText: KodaFormat.quantity(item.quantity, unit: item.unit, locale: locale),
                status: item.status,
                category: item.category,
                storeNames: item.storeNames,
                isText: false,
                recipeTitle: entry.title
            )
        }
    }

    private func recipeSubtitle(_ entry: ShoppingEntry) -> String {
        if entry.items.isEmpty { return String(localized: "shopping.recipe.all-shared") }
        let left = String(localized: "shopping.recipe.left \(entry.pendingItemCount)")
        let frozen =
            entry.frozenItemCount > 0 ? String(localized: "shopping.recipe.frozen \(entry.frozenItemCount)") : nil
        return KodaFormat.joined([left, frozen])
    }
}

/// "Vaciar lista" in the header, once the shopping is done.
private struct ClearListButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("shopping.clear-list", systemImage: "trash")
                .font(KodaTypography.subheadline.weight(.bold))
                .foregroundStyle(KodaColor.textPrimary)
                .padding(.horizontal, KodaSpacing.s + 2)
                .frame(minHeight: KodaSize.hitTarget - 4)
                .background(KodaColor.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(KodaColor.brand.opacity(0.18)) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("shopping-clear-list")
    }
}

/// The quick-add field with product and recipe autocomplete.
private struct ShoppingQuickAdd: View {
    @Bindable var viewModel: ShoppingViewModel
    var focus: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.xs) {
            QuickAddField(placeholderKey: "shopping.add.placeholder", text: $viewModel.quickAddText, focus: focus) {
                Task { await viewModel.send(.submitQuickAdd) }
            }
            let suggestions = viewModel.suggestions
            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { suggestion in
                        Button {
                            Task { await viewModel.send(.pickSuggestion(suggestion)) }
                        } label: {
                            SuggestionLabel(suggestion: suggestion)
                        }
                        .buttonStyle(.plain)
                        if suggestion != suggestions.last {
                            Divider().overlay(KodaColor.chip)
                        }
                    }
                }
                .background(KodaColor.surface, in: RoundedRectangle(cornerRadius: KodaSpacing.m, style: .continuous))
            } else {
                Text("shopping.add.help")
                    .font(KodaTypography.caption)
                    .foregroundStyle(KodaColor.textSecondary)
                    .padding(.horizontal, KodaSpacing.xxs)
            }
        }
    }
}

private struct SuggestionLabel: View {
    let suggestion: ShoppingSuggestion

    var body: some View {
        HStack(spacing: KodaSpacing.s - 2) {
            Image(systemName: icon)
                .foregroundStyle(KodaColor.brandText)
                .frame(width: 24)
            switch suggestion {
            case .product(let product):
                Text(verbatim: product.name)
            case .recipe(let recipe):
                Text("shopping.add.recipe \(recipe.name)")
            case .text(let text):
                Text("shopping.add.text \(text)")
            }
            Spacer()
        }
        .font(KodaTypography.body)
        .foregroundStyle(KodaColor.textPrimary)
        .padding(.horizontal, KodaSpacing.s + 2)
        .padding(.vertical, KodaSpacing.s - 2)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch suggestion {
        case .product: "basket"
        case .recipe: "book.closed"
        case .text: "text.cursor"
        }
    }
}

/// A white card of product rows.
private struct ShoppingRowsCard: View {
    let rows: [ShoppingRow]
    let viewModel: ShoppingViewModel
    var dimmed = false
    let meta: (ShoppingRow) -> String

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                ShoppingRowView(
                    row: row,
                    meta: meta(row),
                    onToggleHave: { Task { await viewModel.send(.toggleHave(row)) } },
                    onToggleFrozen: { Task { await viewModel.send(.toggleFrozen(row)) } }
                )
                .contextMenu {
                    if case .entry = row.source {
                        Button("shopping.remove", systemImage: "trash", role: .destructive) {
                            Task { await viewModel.send(.removeRow(row)) }
                        }
                    }
                }
                if row.id != rows.last?.id {
                    Divider().overlay(KodaColor.background)
                }
            }
        }
        .background(
            dimmed ? KodaColor.surface.opacity(0.55) : KodaColor.surface,
            in: RoundedRectangle(cornerRadius: KodaRadius.card, style: .continuous)
        )
    }
}

/// "EN EL CONGELADOR": what is frozen, the meal it is for and when the reminder comes.
private struct ShoppingFrozenSection: View {
    let rows: [ShoppingRow]
    let viewModel: ShoppingViewModel
    let slotTimes: SlotTimes
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: KodaSpacing.xs) {
            ListLabel(text: String(localized: "shopping.frozen.title \(rows.count)").uppercased(with: locale))
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: KodaSpacing.s) {
                        Image(systemName: "snowflake")
                            .foregroundStyle(KodaColor.taupe)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: row.title)
                                .font(KodaTypography.body.weight(.bold))
                            Text(verbatim: mealText(row))
                                .font(KodaTypography.caption)
                                .foregroundStyle(KodaColor.taupeLight)
                            Text(verbatim: reminderText(row))
                                .font(KodaTypography.caption.weight(.bold))
                                .foregroundStyle(KodaColor.taupe)
                        }
                        Spacer(minLength: 0)
                        Button {
                            Task { await viewModel.send(.toggleFrozen(row)) }
                        } label: {
                            Text("shopping.frozen.remove")
                                .font(KodaTypography.caption.weight(.semibold))
                                .foregroundStyle(KodaColor.cream)
                                .padding(.horizontal, KodaSpacing.s)
                                .frame(minHeight: KodaSize.chipHeight - 2)
                                .overlay { Capsule().strokeBorder(KodaColor.taupe.opacity(0.4)) }
                                .kodaHitTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("frozen-remove-\(row.id)")
                    }
                    .foregroundStyle(KodaColor.cream)
                    .padding(.leading, KodaSpacing.m)
                    .padding(.trailing, KodaSpacing.xs)
                    .padding(.vertical, KodaSpacing.s + 2)
                    if row.id != rows.last?.id {
                        Divider().overlay(KodaColor.taupe.opacity(0.15))
                    }
                }
            }
            .background(KodaColor.onyx, in: RoundedRectangle(cornerRadius: KodaRadius.card, style: .continuous))
            // Onyx on the onyx dark background needs an edge.
            .overlay {
                RoundedRectangle(cornerRadius: KodaRadius.card, style: .continuous).strokeBorder(KodaColor.separator)
            }
        }
    }

    private func mealText(_ row: ShoppingRow) -> String {
        // One product frozen for several recipes lists them all.
        if case .shared = row.source, let recipes = row.recipeTitle {
            return String(localized: "shopping.frozen.for-recipe \(recipes)")
        }
        if let meal = row.frozenItem?.meal, let recipe = meal.recipeName {
            let day = KodaFormat.shortDay(meal.day, locale: locale)
            let slot = String(localized: meal.slot.titleResource).lowercased()
            return String(localized: "shopping.frozen.for \(recipe) \(day) \(slot)")
        }
        if let recipe = row.recipeTitle {
            return String(localized: "shopping.frozen.for-recipe \(recipe)")
        }
        return row.frozenItem == nil
            ? String(localized: "shopping.frozen.pending-sync")
            : String(localized: "shopping.frozen.not-planned")
    }

    private func reminderText(_ row: ShoppingRow) -> String {
        guard let remindAt = row.frozenItem?.defrostRemindAt else {
            return String(localized: "shopping.frozen.reminder-unknown")
        }
        let text = remindAt.formatted(.dateTime.weekday(.abbreviated).day().hour().minute().locale(locale))
        return String(localized: "shopping.frozen.reminder \(text)")
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Shopping · iPhone") {
        ShoppingPreviewFactory.makeShoppingView()
            .kodaPreview()
    }

    #Preview("Shopping · empty") {
        ShoppingPreviewFactory.makeShoppingView(container: PreviewContainer.empty)
            .kodaPreview()
    }

    #Preview("Shopping · dark") {
        ShoppingPreviewFactory.makeShoppingView()
            .kodaPreview()
            .preferredColorScheme(.dark)
    }

    #Preview("Shopping · Mac", traits: .fixedLayout(width: 1100, height: 800)) {
        ShoppingPreviewFactory.makeShoppingView()
            .kodaPreview()
    }
#endif
