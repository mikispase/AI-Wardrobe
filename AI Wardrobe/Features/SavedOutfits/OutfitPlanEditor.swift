import SwiftData
import SwiftUI

struct OutfitPlanEditor: View {
    let images: any ImageStoring
    let onSaved: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Query private var wardrobe: [ClothingItem]
    @State private var model: OutfitPlanEditorModel

    init(images: any ImageStoring, model: OutfitPlanEditorModel, onSaved: @escaping (Date) -> Void) {
        self.images = images
        self.onSaved = onSaved
        _model = State(initialValue: model)
    }

    var body: some View {
        @Bindable var model = model
        let selected = model.selectedClothes(in: wardrobe)
        NavigationStack {
            Form {
                DatePicker("Planned Date", selection: $model.date, in: model.earliestDate..., displayedComponents: .date)
                Section("Clothing") {
                    if !selected.isEmpty {
                        OutfitCollage(items: selected, images: images)
                    }
                    Button("Choose Clothing Photos", systemImage: "photo.on.rectangle") {
                        model.choosingClothes = true
                    }
                }
                if let errorMessage = model.errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.save(timeZone: calendar.timeZone) {
                            onSaved(model.date)
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $model.choosingClothes) {
                NavigationStack {
                    WornClothingPicker(
                        images: images, confirmationTitle: "Use Selected Clothes",
                        selectedIDs: Set(selected.map(\.id)), onSave: model.choose
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { model.choosingClothes = false }
                        }
                    }
                }
            }
        }
    }
}
