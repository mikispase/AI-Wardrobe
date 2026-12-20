import SwiftData
import SwiftUI

@main
struct AI_WardrobeApp: App {
    @State private var storage = Result { try WardrobeStorage() }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let storage):
                let context = storage.container.mainContext
                let repository = SwiftDataClothingRepository(context: context, images: storage.images)
                ContentView(
                    repository: repository,
                    outfits: SwiftDataOutfitRepository(context: context, clothing: repository),
                    images: storage.images,
                    ai: FoundationModelsService(),
                    transfer: WardrobeTransferService(context: context, images: storage.images)
                )
                .modelContainer(storage.container)
            case .failure:
                ContentUnavailableView {
                    Label("Wardrobe Unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Your local wardrobe could not be opened.")
                } actions: {
                    Button("Try Again") { storage = Result { try WardrobeStorage() } }
                }
            }
        }
    }
}
