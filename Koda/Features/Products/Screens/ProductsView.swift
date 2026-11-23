import SwiftUI

/// Product catalog (pushed from Recetas · Productos).
struct ProductsView: View {
    @State private var viewModel: ProductsViewModel
    private let container: DependencyContainer

    init(viewModel: ProductsViewModel, container: DependencyContainer = .shared) {
        _viewModel = State(initialValue: viewModel)
        self.container = container
    }

    var body: some View {
        List {
            if viewModel.state == .ready, viewModel.products.isEmpty {
                EmptyStateView(
                    titleKey: "products.empty.title",
                    messageKey: "products.empty.message",
                    actionKey: "products.new"
                ) {
                    Task { await viewModel.send(.newProduct) }
                }
                .listRowBackground(Color.clear)
            } else if viewModel.state == .ready, viewModel.sections.isEmpty {
                ContentUnavailableView.search(text: viewModel.searchText)
                    .listRowBackground(Color.clear)
            }
            ForEach(viewModel.sections) { section in
                Section {
                    ForEach(section.products) { product in
                        NavigationLink(value: AppRoute.product(id: product.id)) {
                            ProductRow(product: product, stores: viewModel.storeNames(for: product)) {
                                Task { await viewModel.send(.addToShopping(product)) }
                            }
                        }
                        .swipeActions {
                            Button("products.delete", systemImage: "trash", role: .destructive) {
                                Task { await viewModel.send(.delete(product)) }
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button("products.add-to-shopping", systemImage: "cart.badge.plus") {
                                Task { await viewModel.send(.addToShopping(product)) }
                            }
                            .tint(KodaColor.brand)
                        }
                        // Long press (right click on the Mac): add to the list without opening the detail.
                        .contextMenu {
                            ProductActions(
                                product: product,
                                onAddToShopping: { Task { await viewModel.send(.addToShopping(product)) } },
                                onToggleFavorite: { Task { await viewModel.send(.toggleFavorite(product)) } },
                                onDelete: { Task { await viewModel.send(.delete(product)) } }
                            )
                        }
                    }
                } header: {
                    switch section.kind {
                    case .favorites: Text("products.section.favorites")
                    case .category(let category): Text(category.titleKey)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(KodaColor.background)
        .kodaAnimation(value: viewModel.products)
        .feedbackHaptic(viewModel.feedback)
        .searchable(text: $viewModel.searchText, prompt: Text("products.search"))
        .navigationTitle(Text("products.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("products.new", systemImage: "plus") {
                    Task { await viewModel.send(.newProduct) }
                }
                .accessibilityIdentifier("products-new")
            }
        }
        .toast($viewModel.toast)
        .sheet(item: $viewModel.presentedSheet) { _ in
            NavigationStack {
                ProductEditorView(
                    viewModel: Assembly.makeProductEditorViewModel(productID: nil, container: container),
                    presentation: .sheet
                )
            }
            .platformSheetSize(width: 520, height: 640)
        }
        .task { await viewModel.send(.appeared) }
    }
}

/// The long-press menu of a product: to the list, favourite, delete.
private struct ProductActions: View {
    let product: Product
    let onAddToShopping: () -> Void
    let onToggleFavorite: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button("products.add-to-shopping", systemImage: "cart.badge.plus", action: onAddToShopping)
        Button(
            product.isFavorite ? "product.favorite.remove" : "product.favorite.add",
            systemImage: product.isFavorite ? "heart.slash" : "heart",
            action: onToggleFavorite
        )
        Divider()
        Button("products.delete", systemImage: "trash", role: .destructive, action: onDelete)
    }
}

private struct ProductRow: View {
    let product: Product
    let stores: [String]
    let onAddToShopping: () -> Void

    var body: some View {
        HStack(spacing: KodaSpacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: [product.emoji, product.name].compactMap { $0 }.joined(separator: " "))
                    .font(KodaTypography.body.weight(.semibold))
                let detail = KodaFormat.joined([
                    product.defaultUnit,
                    stores.isEmpty ? nil : stores.joined(separator: ", "),
                    product.pricePerKg.map { $0.formatted(.currency(code: "EUR")) + "/kg" },
                ])
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(KodaTypography.footnote)
                        .foregroundStyle(KodaColor.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if product.isFavorite {
                Image(systemName: "heart.fill")
                    .font(KodaTypography.footnote)
                    .foregroundStyle(KodaColor.brandText)
                    .accessibilityLabel(Text("product.favorite"))
            }
            // One tap to the shopping list, without opening the product (borderless: the row still navigates).
            Button(action: onAddToShopping) {
                Image(systemName: "cart.badge.plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(KodaColor.brandText)
                    .frame(width: KodaSize.hitTarget, height: KodaSize.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(Text("products.add-to-shopping"))
            .accessibilityLabel(Text("products.add-to-shopping"))
            .accessibilityIdentifier("product-add-to-shopping-\(product.id)")
        }
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Products · iPhone") {
        ProductsPreviewFactory.makeProductsView()
            .kodaPreview()
    }

    #Preview("Products · empty") {
        ProductsPreviewFactory.makeProductsView(container: PreviewContainer.empty)
            .kodaPreview()
    }

    #Preview("Products · dark") {
        ProductsPreviewFactory.makeProductsView()
            .kodaPreview()
            .preferredColorScheme(.dark)
    }

    #Preview("Products · Mac", traits: .fixedLayout(width: 1000, height: 700)) {
        ProductsPreviewFactory.makeProductsView()
            .kodaPreview()
    }
#endif
