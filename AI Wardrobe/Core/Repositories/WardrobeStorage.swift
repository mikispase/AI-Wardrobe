import Foundation
import SwiftData

struct WardrobeStorage {
    let directory: URL
    let container: ModelContainer
    var images: LocalImageStorage { LocalImageStorage(directory: directory.appending(path: "Images")) }

    init() throws {
        let manager = FileManager.default
        var directory = try manager.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appending(path: "Wardrobe", directoryHint: .isDirectory)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        let schema = Schema([ClothingItem.self, Outfit.self, OutfitWear.self, OutfitPlan.self])
        let configuration = ModelConfiguration(
            schema: schema, url: directory.appending(path: "Wardrobe.store"), cloudKitDatabase: .none
        )
        container = try ModelContainer(for: schema, configurations: [configuration])
        self.directory = directory
    }
}
