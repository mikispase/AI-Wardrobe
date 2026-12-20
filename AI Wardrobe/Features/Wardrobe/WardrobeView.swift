import SwiftData
import SwiftUI

struct WardrobeView: View {
    @Binding var category: ClothingCategory?
    @Binding var search: String
    @Binding var favoritesOnly: Bool
    let repository: any ClothingRepository
    let images: any ImageStoring
    let ai: any ClothingAnalyzing
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var adding = false
    @State private var filtersVisible = true
    @State private var viewportWidth: CGFloat = 0

    var body: some View {
        let filtered = WardrobeViewModel.filtered(items: items, category: category, search: search, favoritesOnly: favoritesOnly)
        let count = WardrobeViewModel.columnCount(for: viewportWidth, isAccessibilitySize: textSize.isAccessibilitySize)
        ScrollView {
            VStack(spacing: 0) {
                filters
                    .padding(.horizontal, 16)
                    .onScrollVisibilityChange(threshold: 0.01) { filtersVisible = $0 }
                if filtered.isEmpty {
                    emptyState
                } else {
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
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            viewportWidth = width
        }
        .navigationTitle("Wardrobe")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(for: UUID.self) { id in
            if let item = items.first(where: { $0.id == id }) {
                ClothingDetail(item: item, repository: repository, images: images, ai: ai)
            } else {
                ContentUnavailableView("Clothing Unavailable", systemImage: "hanger")
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search clothes or colors")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !filtersVisible {
                    Menu {
                        categoryPicker.pickerStyle(.inline)
                    } label: {
                        Label("Categories", systemImage: category == nil
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityValue(category.map { Text($0.title) } ?? Text("All Categories"))

                    Button("Favorites", systemImage: favoritesOnly ? "heart.fill" : "heart") {
                        favoritesOnly.toggle()
                    }
                    .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
                }
                Button("Add Clothing", systemImage: "plus") { adding = true }
            }
        }
        .sheet(isPresented: $adding) { ClothingEditor(item: nil, repository: repository, images: images, ai: ai) }
    }

    private var filters: some View {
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
    }

    @ViewBuilder
    private var emptyState: some View {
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
        LocalizedClothingDetails(item: item) { details, translated in
            VStack(alignment: .leading, spacing: 4) {
                ClothingPhotoView(item: item, images: images).aspectRatio(0.9, contentMode: .fit)
                Text(details.name).font(.headline)
                Text("\(Text(item.category.title)) · \(details.primaryColor)")
                    .font(.subheadline).foregroundStyle(.secondary)
                if translated { ClothingTranslationAttribution() }
            }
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
        LocalizedClothingDetails(item: item) { details, translated in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ClothingPhotoView(item: item, images: images).frame(height: 330)
                    LabeledContent("Category") { Text(item.category.title) }
                    LabeledContent("Color", value: details.colors.joined(separator: ", "))
                    LabeledContent("Style") { Text(item.style.title) }
                    if !item.seasons.isEmpty {
                        LabeledContent("Seasons", value: item.seasons.map { AppLanguage.current.resolve($0.title) }
                            .formatted(.list(type: .and).locale(AppLanguage.current.locale)))
                    }
                    if !details.description.isEmpty { Text(details.description) }
                    if translated { ClothingTranslationAttribution() }
                    Button("Delete Clothing", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
                .padding()
            }
            .navigationTitle(details.name)
        }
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

struct LocalizedClothingDetails<Content: View>: View {
    let item: ClothingItem
    @ViewBuilder let content: (ClothingText, Bool) -> Content
    @Environment(\.locale) private var locale
    @State private var translation: Translation?

    private struct Request: Equatable {
        let text: ClothingText
        let language: String
    }

    private struct Translation {
        let request: Request
        let text: ClothingText
    }

    var body: some View {
        let text = ClothingDraft(item: item).text
        let language = locale.language.languageCode?.identifier ?? "en"
        let request = Request(text: text, language: item.hasEnglishAnalysis == true ? language : "en")
        let translated = translation.flatMap { $0.request == request ? $0.text : nil }
        content(translated ?? text, translated != nil)
            .task(id: request) {
                guard request.language != "en", translation?.request != request,
                      let translated = try? await text.translated(from: "en", to: request.language),
                      !Task.isCancelled else { return }
                translation = Translation(request: request, text: translated)
            }
    }
}

struct ClothingTranslationAttribution: View {
    var body: some View {
        EmptyView()
//        Image(.googleTranslateAttribution)
//            .resizable()
//            .scaledToFit()
//            .frame(maxWidth: 130)
//            .padding(4)
//            .background(.white, in: .rect(cornerRadius: 4))
//            .accessibilityLabel("Powered by Google Translate")
    }
}
