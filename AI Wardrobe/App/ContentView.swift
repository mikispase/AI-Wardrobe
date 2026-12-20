import SwiftUI

enum WardrobeTab: Hashable {
    case home, wardrobe, outfits, settings
}

enum OutfitSheet: String, Identifiable {
    case generator, manual, calendar, chat

    var id: Self { self }
}

struct ContentView: View {
    let repository: any ClothingRepository
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let ai: FoundationModelsService
    let transfer: WardrobeTransferService
    @State private var navigation = AppNavigationModel()

    var body: some View {
        @Bindable var navigation = navigation
        TabView(selection: $navigation.selection) {
            Tab("Home", systemImage: "house", value: .home) {
                NavigationStack {
                    HomeView(
                        clothing: repository, outfits: outfits, images: images, ai: ai,
                        openOutfitSheet: { navigation.outfitSheet = $0 },
                        showAllClothing: { navigation.openWardrobe(nil) },
                        showCategories: navigation.openCategories,
                        showSaved: navigation.openSavedOutfits
                    )
                }
            }
            Tab("Wardrobe", systemImage: "hanger", value: .wardrobe) {
                NavigationStack(path: $navigation.wardrobePath) {
                    WardrobeView(
                        category: $navigation.category, search: $navigation.wardrobeSearch,
                        favoritesOnly: $navigation.wardrobeFavoritesOnly,
                        repository: repository, images: images, ai: ai
                    )
                    .navigationDestination(for: WardrobeRoute.self) { _ in
                        WardrobeCategoriesView { navigation.openWardrobe($0) }
                    }
                }
            }
            Tab("Outfits", systemImage: "square.grid.2x2", value: .outfits) {
                NavigationStack(path: $navigation.outfitPath) {
                    OutfitsHub(outfits: outfits, images: images) { navigation.outfitSheet = $0 }
                }
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                NavigationStack { SettingsView(ai: ai, transfer: transfer) }
            }
        }
        .tint(Color(uiColor: .label))
        .sheet(item: $navigation.outfitSheet) { sheet in
            NavigationStack {
                OutfitSheetContent(
                    sheet: sheet, repository: repository, outfits: outfits, images: images, ai: ai,
                    close: { navigation.outfitSheet = nil }
                )
            }
            .tint(Color(uiColor: .label))
        }
    }
}

private struct OutfitSheetContent: View {
    let sheet: OutfitSheet
    let repository: any ClothingRepository
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let ai: FoundationModelsService
    let close: () -> Void

    var body: some View {
        Group {
            switch sheet {
            case .generator:
                OutfitGeneratorView(clothing: repository, outfits: outfits, images: images, ai: ai, close: close)
            case .manual:
                ManualOutfitView(repository: outfits, images: images)
            case .calendar:
                OutfitCalendarView(images: images, repository: outfits)
            case .chat:
                WardrobeChatView(clothing: repository, outfits: outfits, images: images, ai: ai)
            }
        }
        .toolbar {
            if sheet != .generator {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark", action: close)
                }
            }
        }
    }
}
