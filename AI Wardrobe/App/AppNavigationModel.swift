import SwiftUI

enum WardrobeRoute: Hashable {
    case categories
}

@Observable
final class AppNavigationModel {
    var category: ClothingCategory?
    var wardrobeSearch = ""
    var wardrobeFavoritesOnly = false
    var selection: WardrobeTab = .home
    var wardrobePath = NavigationPath()
    var outfitPath = NavigationPath()
    var outfitSheet: OutfitSheet?

    func openWardrobe(_ category: ClothingCategory?) {
        wardrobePath = NavigationPath()
        self.category = category
        wardrobeSearch = ""
        wardrobeFavoritesOnly = false
        selection = .wardrobe
    }

    func openCategories() {
        wardrobePath = NavigationPath([WardrobeRoute.categories])
        selection = .wardrobe
    }

    func openSavedOutfits() {
        outfitPath = NavigationPath([OutfitsRoute.saved])
        selection = .outfits
    }
}
