import Foundation
import SwiftData

@Model
final class OutfitPlan {
    @Attribute(.unique) var key: String
    var outfitID: UUID
    var dayKey: Int
    var createdAt: Date
    var clothingIDs: [UUID]?
    var clothingNames: [String]?

    init(
        outfitID: UUID, dayKey: Int, createdAt: Date = .now,
        clothingIDs: [UUID]? = nil, clothingNames: [String]? = nil
    ) {
        key = OutfitWear.entryKey(outfitID: outfitID, dayKey: dayKey)
        self.outfitID = outfitID
        self.dayKey = dayKey
        self.createdAt = createdAt
        self.clothingIDs = clothingIDs
        self.clothingNames = clothingNames
    }

    func preview(
        outfits: [Outfit], wardrobe: [ClothingItem]
    ) -> (name: String, items: [ClothingItem], missingNames: [String])? {
        if let ids = clothingIDs, let names = clothingNames {
            let selected = Set(ids)
            let items = wardrobe.filter { selected.contains($0.id) }
            let available = Set(items.map(\.id))
            let missing = zip(ids, names).filter { !available.contains($0.0) }.map { $0.1 }
            return (AppLanguage.current.resolve("Wardrobe Outfit"), items, missing)
        }
        guard let outfit = outfits.first(where: { $0.id == outfitID }) else { return nil }
        return (outfit.name, outfit.clothingItems, [])
    }
}
