import SwiftUI

@Observable
final class AppNavigationModel {
    var category: ClothingCategory?
    var selection: WardrobeTab = .home
    var wardrobePath = NavigationPath()
    var outfitPath = NavigationPath()
    var outfitSheet: OutfitSheet?

    func openWardrobe(_ category: ClothingCategory?) {
        wardrobePath = NavigationPath()
        self.category = category
        selection = .wardrobe
    }

    func openSavedOutfits() {
        outfitPath = NavigationPath([OutfitsRoute.saved])
        selection = .outfits
    }
}
