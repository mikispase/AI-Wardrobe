import Foundation
import Observation

@Observable
final class OutfitResultModel {
    let preferences: OutfitPreferences
    private(set) var suggestion: OutfitSuggestion
    var favorite = false
    var errorMessage: String?

    private let repository: any OutfitRepository

    init(suggestion: OutfitSuggestion, preferences: OutfitPreferences, repository: any OutfitRepository) {
        self.suggestion = suggestion
        self.preferences = preferences
        self.repository = repository
    }

    func pieces(in wardrobe: [ClothingItem]) -> [ClothingItem] {
        wardrobe.filter { suggestion.clothingIDs.contains($0.id) }
    }

    func isValid(_ pieces: [ClothingItem]) -> Bool {
        pieces.count == suggestion.clothingIDs.count &&
        OutfitRules.valid(pieces.map { WardrobeCandidate($0) }, for: preferences)
    }

    func alternatives(for original: ClothingItem, in wardrobe: [ClothingItem]) -> [ClothingItem] {
        wardrobe.filter { candidate in
            guard candidate.category.outfitSlot == original.category.outfitSlot,
                  !suggestion.clothingIDs.contains(candidate.id) else { return false }
            let ids = replacementIDs(original: original, replacement: candidate)
            let updated = wardrobe.filter { ids.contains($0.id) }
            return updated.count == ids.count && OutfitRules.valid(updated.map { WardrobeCandidate($0) }, for: preferences)
        }
    }

    func replace(_ original: ClothingItem, with replacement: ClothingItem) {
        suggestion.clothingIDs = replacementIDs(original: original, replacement: replacement)
        suggestion.explanation = ""
    }

    func save(markAsWorn: Bool = false) -> Bool {
        do {
            _ = try repository.save(
                suggestion, preferences: preferences, favorite: favorite,
                wornOn: markAsWorn ? .now : nil, timeZone: .current
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func replacementIDs(original: ClothingItem, replacement: ClothingItem) -> [UUID] {
        suggestion.clothingIDs.map { $0 == original.id ? replacement.id : $0 }
    }
}
