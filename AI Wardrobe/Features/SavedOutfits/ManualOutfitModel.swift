import Foundation
import Observation

@Observable
final class ManualOutfitModel {
    var usesDress = false
    var selectedIDs: [OutfitSlot: UUID] = [:]
    var name = ""
    var occasion: Occasion = .casual
    var notes = ""
    var favorite = false
    var errorMessage: String?

    private let repository: any OutfitRepository
    private let outfit: Outfit?
    var isEditing: Bool { outfit != nil }

    init(repository: any OutfitRepository, editing outfit: Outfit?) {
        self.repository = repository
        self.outfit = outfit
        guard let outfit else { return }

        for item in outfit.clothingItems.sorted(by: { $0.createdAt < $1.createdAt }) {
            if let slot = item.category.outfitSlot, selectedIDs[slot] == nil { selectedIDs[slot] = item.id }
        }
        usesDress = selectedIDs[.dress] != nil
        name = outfit.name
        occasion = outfit.occasion
        notes = outfit.outfitDescription
        favorite = outfit.isFavorite
    }

    var slots: [OutfitSlot] {
        (usesDress ? [.dress] : [.top, .bottom]) + [.shoes, .outerwear, .accessory]
    }

    func options(for slot: OutfitSlot, in wardrobe: [ClothingItem]) -> [ClothingItem] {
        wardrobe.filter { $0.category.outfitSlot == slot }
    }

    func selectedItem(for slot: OutfitSlot, from items: [ClothingItem]) -> ClothingItem? {
        guard let id = selectedIDs[slot] else { return nil }
        return items.first { $0.id == id && $0.category.outfitSlot == slot }
    }

    func selectedItems(in wardrobe: [ClothingItem]) -> [ClothingItem] {
        slots.compactMap { selectedItem(for: $0, from: wardrobe) }
    }

    func isComplete(_ items: [ClothingItem]) -> Bool {
        OutfitRules.complete(items.compactMap { $0.category.outfitSlot })
    }

    func canSave(_ items: [ClothingItem]) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isComplete(items)
    }

    func save(items: [ClothingItem]) -> Bool {
        let suggestion = OutfitSuggestion(
            name: name, clothingIDs: items.map(\.id),
            explanation: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        do {
            if let outfit {
                try repository.update(outfit, with: suggestion, occasion: occasion, favorite: favorite)
            } else {
                _ = try repository.saveManual(suggestion, occasion: occasion, favorite: favorite)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
