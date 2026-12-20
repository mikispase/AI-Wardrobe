import SwiftData
import SwiftUI

struct ManualOutfitView: View {
    let images: any ImageStoring

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var wardrobe: [ClothingItem]
    @State private var model: ManualOutfitModel
    @State private var choosingSlot: OutfitSlot?

    init(repository: any OutfitRepository, images: any ImageStoring, editing outfit: Outfit? = nil) {
        self.images = images
        _model = State(initialValue: ManualOutfitModel(repository: repository, editing: outfit))
    }

    var body: some View {
        @Bindable var model = model
        let selectedItems = model.selectedItems(in: wardrobe)
        let isComplete = model.isComplete(selectedItems)
        Form {
            if !selectedItems.isEmpty {
                Section("Preview") {
                    OutfitCollage(items: selectedItems, images: images)
                }
            }
            Section {
                Picker("Outfit Type", selection: $model.usesDress) {
                    Text("Top and Bottom").tag(false)
                    Text("Dress").tag(true)
                }
                .pickerStyle(.segmented)
                ForEach(model.slots) { slot in
                    let options = model.options(for: slot, in: wardrobe)
                    OutfitPieceRow(slot: slot, selected: model.selectedItem(for: slot, from: options), hasOptions: !options.isEmpty) {
                        choosingSlot = slot
                    }
                }
            } header: {
                Text("Clothing")
            } footer: {
                if !isComplete {
                    Text(model.usesDress ? "Choose a dress and shoes." : "Choose a top, a bottom, and shoes.")
                }
            }
            Section("Details") {
                TextField("Outfit Name", text: $model.name)
                Picker("Occasion", selection: $model.occasion) {
                    ForEach(Occasion.allCases) { Text($0.title).tag($0) }
                }
                TextField("Notes (Optional)", text: $model.notes, axis: .vertical)
                Toggle("Favorite", systemImage: "heart", isOn: $model.favorite)
            }
        }
        .navigationTitle(model.isEditing ? "Edit Outfit" : "Create Outfit")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save Outfit") {
                    if model.save(items: selectedItems) { dismiss() }
                }
                .disabled(!model.canSave(selectedItems))
            }
        }
        .sheet(item: $choosingSlot) { slot in
            OutfitPhotoPicker(
                slot: slot,
                items: model.options(for: slot, in: wardrobe),
                selectedID: model.selectedIDs[slot],
                images: images
            ) { model.selectedIDs[slot] = $0 }
        }
        .alert("Couldn’t Save Outfit", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct OutfitPieceRow: View {
    let slot: OutfitSlot
    let selected: ClothingItem?
    let hasOptions: Bool
    let onChoose: () -> Void

    var body: some View {
        Button(action: onChoose) {
            HStack(spacing: 10) {
                Text(slot.manualTitle)
                Spacer()
                if let selected {
                    Text(selected.name).foregroundStyle(.secondary)
                } else {
                    Text(!hasOptions ? "No Items" : "Choose Photo").foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!hasOptions)
    }
}

private struct OutfitPhotoPicker: View {
    let slot: OutfitSlot
    let items: [ClothingItem]
    let selectedID: UUID?
    let images: any ImageStoring
    let onSelect: (UUID?) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var search = ""

    var body: some View {
        let selectedIDs: Set<UUID> = selectedID.map { [$0] } ?? []
        let visible = ClothingPhotoSelectionModel.matching(items, search: search, selectedIDs: selectedIDs)

        NavigationStack {
            Group {
                if visible.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: textSize.isAccessibilitySize ? 1 : 2),
                            spacing: 16
                        ) {
                            ForEach(visible) { item in
                                let isSelected = selectedID == item.id
                                ClothingSelectionCard(item: item, images: images, selected: isSelected) {
                                    onSelect(isSelected ? nil : item.id)
                                    dismiss()
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle(slot.manualTitle)
            .searchable(text: $search, prompt: "Search clothes or colors")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if selectedID != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Clear Selection") {
                            onSelect(nil)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private extension OutfitSlot {
    var manualTitle: LocalizedStringResource {
        switch self {
        case .top: "Top"
        case .bottom: "Bottom"
        case .dress: "Dress"
        case .outerwear: "Outerwear"
        case .shoes: "Shoes"
        case .accessory: "Accessory"
        }
    }
}
