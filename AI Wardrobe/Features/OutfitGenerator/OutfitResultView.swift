import SwiftData
import SwiftUI

struct OutfitResultView: View {
    let images: any ImageStoring
    let regenerate: () -> Void
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var wardrobe: [ClothingItem]
    @State private var model: OutfitResultModel
    @State private var replacementTarget: ClothingItem?

    init(
        suggestion: OutfitSuggestion, preferences: OutfitPreferences, outfits: any OutfitRepository,
        images: any ImageStoring, regenerate: @escaping () -> Void, onSave: @escaping () -> Void
    ) {
        _model = State(initialValue: OutfitResultModel(suggestion: suggestion, preferences: preferences, repository: outfits))
        self.images = images
        self.regenerate = regenerate
        self.onSave = onSave
    }

    var body: some View {
        let pieces = model.pieces(in: wardrobe)
        let isValid = model.isValid(pieces)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                OutfitCollage(items: pieces, images: images)
                if !model.suggestion.explanation.isEmpty { Text(model.suggestion.explanation) }
                if !isValid {
                    Label("This outfit no longer matches your wardrobe or preferences.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                }
                if isValid {
                    ForEach(pieces.filter { $0.id != model.preferences.requiredID }) { piece in
                        Button {
                            replacementTarget = piece
                        } label: {
                            LabeledContent(piece.name) {
                                Text("Replace")
                            }
                        }
                    }
                }
                Button("Save Outfit", systemImage: "bookmark") {
                    if model.save() { onSave() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
                Button("Save & Mark as Worn", systemImage: "calendar.badge.plus") {
                    if model.save(markAsWorn: true) { onSave() }
                }
                .buttonStyle(.bordered)
                .disabled(!isValid)
                Button("Generate Another Outfit", systemImage: "sparkles") {
                    regenerate()
                    dismiss()
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .navigationTitle(model.suggestion.name)
        .toolbar {
            Button(model.favorite ? "Remove from Favorites" : "Favorite", systemImage: model.favorite ? "heart.fill" : "heart") {
                model.favorite.toggle()
            }
        }
        .sheet(item: $replacementTarget) { original in
            NavigationStack {
                let options = model.alternatives(for: original, in: wardrobe)
                List {
                    if options.isEmpty {
                        ContentUnavailableView("No Suitable Replacement", systemImage: "hanger")
                    }
                    ForEach(options) { item in
                        Button {
                            model.replace(original, with: item)
                            replacementTarget = nil
                        } label: {
                            HStack(spacing: 12) {
                                ClothingPhotoView(item: item, images: images)
                                    .frame(width: 60, height: 60)
                                Text(item.name)
                            }
                        }
                    }
                }
                .navigationTitle("Replace Clothing")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { replacementTarget = nil } } }
            }
        }
        .alert("Outfit Error", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
