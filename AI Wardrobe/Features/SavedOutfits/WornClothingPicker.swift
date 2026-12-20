import SwiftData
import SwiftUI

struct WornClothingPicker: View {
    let images: any ImageStoring
    private let confirmationTitle: LocalizedStringKey

    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var wardrobe: [ClothingItem]
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var model: ClothingPhotoSelectionModel
    @State private var search = ""

    init(
        images: any ImageStoring, confirmationTitle: LocalizedStringKey = "Add to Calendar",
        selectedIDs: Set<UUID> = [], onSave: @escaping (Set<UUID>) throws -> Void
    ) {
        self.images = images
        self.confirmationTitle = confirmationTitle
        _model = State(initialValue: ClothingPhotoSelectionModel(selectedIDs: selectedIDs, onSave: onSave))
    }

    private var visible: [ClothingItem] {
        ClothingPhotoSelectionModel.matching(wardrobe, search: search, selectedIDs: model.selectedIDs)
    }

    var body: some View {
        let visible = visible
        Group {
            if wardrobe.isEmpty {
                ContentUnavailableView("No Clothing Photos", systemImage: "hanger")
            } else if visible.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: textSize.isAccessibilitySize ? 1 : 2),
                        spacing: 16
                    ) {
                        ForEach(visible) { item in
                            ClothingSelectionCard(item: item, images: images, selected: model.selectedIDs.contains(item.id)) {
                                model.toggle(item.id)
                            }
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Clothing Photos")
        .searchable(text: $search, prompt: "Search clothes or colors")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(confirmationTitle, action: model.save)
                    .disabled(model.selectedIDs.isEmpty)
            }
        }
        .alert("Couldn’t Add Outfit", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}

struct ClothingSelectionCard: View {
    let item: ClothingItem
    let images: any ImageStoring
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ClothingCard(item: item, images: images)
                .padding(5)
                .overlay {
                    RoundedRectangle(cornerRadius: 17)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
                }
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title2)
                            .padding(8)
                            .background(.background, in: .circle)
                            .padding(9)
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
