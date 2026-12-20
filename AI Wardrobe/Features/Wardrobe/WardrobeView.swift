import SwiftData
import SwiftUI

struct WardrobeView: View {
    @Binding var category: ClothingCategory?
    let repository: any ClothingRepository
    let images: any ImageStoring
    let ai: any ClothingAnalyzing
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var search = ""
    @State private var adding = false
    @State private var favoritesOnly = false

    var body: some View {
        let filtered = WardrobeViewModel.filtered(items: items, category: category, search: search, favoritesOnly: favoritesOnly)
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    categoryPicker
                    Spacer()
                    favoritesToggle
                }
                VStack(alignment: .leading) {
                    categoryPicker
                    favoritesToggle
                }
            }
            .padding(.horizontal)
            if filtered.isEmpty {
                if items.isEmpty {
                    ContentUnavailableView {
                        Label("Your Wardrobe Is Empty", systemImage: "hanger")
                    } description: {
                        Text("Add a photo of something you wear.")
                    } actions: {
                        Button("Add Clothing") { adding = true }.buttonStyle(.borderedProminent)
                    }
                } else if favoritesOnly {
                    ContentUnavailableView {
                        Label("No Matching Favorites", systemImage: "heart")
                    } actions: {
                        Button("Show All Clothes") { favoritesOnly = false }
                    }
                } else {
                    ContentUnavailableView("No Matching Clothes", systemImage: "magnifyingglass")
                }
            } else {
                GeometryReader { viewport in
                    ScrollView {
                        let count = WardrobeViewModel.columnCount(for: viewport.size.width, isAccessibilitySize: textSize.isAccessibilitySize)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: count), spacing: 20) {
                            ForEach(filtered) { item in
                                NavigationLink(value: item.id) {
                                    ClothingCard(item: item, images: images)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .navigationTitle("Wardrobe")
        .navigationDestination(for: UUID.self) { id in
            if let item = items.first(where: { $0.id == id }) {
                ClothingDetail(item: item, repository: repository, images: images, ai: ai)
            } else {
                ContentUnavailableView("Clothing Unavailable", systemImage: "hanger")
            }
        }
        .searchable(text: $search, prompt: "Search clothes or colors")
        .toolbar { Button("Add Clothing", systemImage: "plus") { adding = true } }
        .sheet(isPresented: $adding) { ClothingEditor(item: nil, repository: repository, images: images, ai: ai) }
    }

    private var categoryPicker: some View {
        Picker("Category", selection: $category) {
            Text("All Categories").tag(ClothingCategory?.none)
            ForEach(ClothingCategory.allCases) { Text($0.title).tag(Optional($0)) }
        }
    }

    private var favoritesToggle: some View {
        Toggle(isOn: $favoritesOnly) {
            Label("Favorites", systemImage: favoritesOnly ? "heart.fill" : "heart")
        }
        .toggleStyle(.button)
    }
}

struct ClothingCard: View {
    let item: ClothingItem
    let images: any ImageStoring

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ClothingPhotoView(item: item, images: images).aspectRatio(0.9, contentMode: .fit)
            Text(item.name).font(.headline)
            Text("\(String(localized: item.category.title)) · \(item.primaryColor)")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ClothingDetail: View {
    let item: ClothingItem
    let repository: any ClothingRepository
    let images: any ImageStoring
    let ai: any ClothingAnalyzing
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var model: ClothingDetailModel

    init(item: ClothingItem, repository: any ClothingRepository, images: any ImageStoring, ai: any ClothingAnalyzing) {
        self.item = item
        self.repository = repository
        self.images = images
        self.ai = ai
        _model = State(initialValue: ClothingDetailModel(item: item, repository: repository))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ClothingPhotoView(item: item, images: images).frame(height: 330)
                LabeledContent("Category", value: String(localized: item.category.title))
                LabeledContent("Color", value: ([item.primaryColor] + item.secondaryColors).joined(separator: ", "))
                LabeledContent("Style", value: String(localized: item.style.title))
                if !item.seasons.isEmpty {
                    LabeledContent("Seasons", value: item.seasons.map { String(localized: $0.title) }.joined(separator: ", "))
                }
                if !item.itemDescription.isEmpty { Text(item.itemDescription) }
                Button("Delete Clothing", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
            .padding()
        }
        .navigationTitle(item.name)
        .toolbar {
            Button(item.isFavorite ? "Remove from Favorites" : "Favorite", systemImage: item.isFavorite ? "heart.fill" : "heart") {
                model.toggleFavorite()
            }
            Button("Edit") { editing = true }
        }
        .sheet(isPresented: $editing) { ClothingEditor(item: item, repository: repository, images: images, ai: ai) }
        .confirmationDialog("Delete this clothing item?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Clothing", role: .destructive) {
                if model.delete() { dismiss() }
            }
        } message: {
            Text("The item will also be removed from outfits that contain it.")
        }
        .alert("Wardrobe Error", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
