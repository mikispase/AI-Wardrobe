import Foundation
import Observation

enum WardrobeViewModel {
    static func categoryCounts(in items: [ClothingItem]) -> [ClothingCategory: Int] {
        Dictionary(grouping: items, by: \.category).mapValues(\.count)
    }

    static func filtered(
        items: [ClothingItem], category: ClothingCategory?, search: String, favoritesOnly: Bool
    ) -> [ClothingItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            (!favoritesOnly || item.isFavorite) &&
            (category == nil || item.category == category) &&
            (query.isEmpty || ([item.name, item.primaryColor] + item.secondaryColors)
                .contains { $0.localizedStandardContains(query) })
        }
    }

    static func columnCount(for width: CGFloat, isAccessibilitySize: Bool) -> Int {
        if isAccessibilitySize { return 1 }
        switch width {
        case 940...: return 4
        case 650...: return 3
        default: return 2
        }
    }
}

@Observable
final class ClothingDetailModel {
    var errorMessage: String?
    private let item: ClothingItem
    private let repository: any ClothingRepository

    init(item: ClothingItem, repository: any ClothingRepository) {
        self.item = item
        self.repository = repository
    }

    func toggleFavorite() {
        do { try repository.toggleFavorite(item) }
        catch { errorMessage = error.localizedDescription }
    }

    func delete() -> Bool {
        do {
            try repository.delete(item)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
