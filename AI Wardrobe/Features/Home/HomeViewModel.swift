import Foundation

enum HomeViewModel {
    static func categories(in items: [ClothingItem]) -> [ClothingCategory] {
        let categories = Set(items.map(\.category))
        return ClothingCategory.allCases.filter { categories.contains($0) }
    }
}
