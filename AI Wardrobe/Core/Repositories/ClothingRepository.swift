import Foundation
import SwiftData

struct ClothingDraft {
    var name = ""
    var category: ClothingCategory = .other
    var primaryColor = ""
    var secondaryColors = ""
    var style: ClothingStyle = .other
    var seasons: Set<Season> = []
    var description = ""

    init(item: ClothingItem? = nil) {
        guard let item else { return }
        name = item.name
        category = item.category
        primaryColor = item.primaryColor
        secondaryColors = item.secondaryColors.joined(separator: ", ")
        style = item.style
        seasons = Set(item.seasons)
        description = item.itemDescription
    }
}

struct ClothingPhoto {
    let original: Data
    var cutout: Data?
}

enum WardrobeError: LocalizedError {
    case missingDetails, itemRemoved

    var errorDescription: String? {
        switch self {
        case .missingDetails: String(localized: "Add a photo, a name, and a primary color.")
        case .itemRemoved: String(localized: "This item has been removed from your wardrobe.")
        }
    }
}

protocol ClothingRepository {
    func allItems() throws -> [ClothingItem]
    func matchingPhoto(_ photo: Data, excluding itemID: UUID?) throws -> ClothingItem?
    func save(_ draft: ClothingDraft, photo: ClothingPhoto?, editing item: ClothingItem?) throws
    func delete(_ item: ClothingItem) throws
    func toggleFavorite(_ item: ClothingItem) throws
}

struct SwiftDataClothingRepository: ClothingRepository {
    let context: ModelContext
    let images: any ImageStoring

    func allItems() throws -> [ClothingItem] {
        try context.fetch(FetchDescriptor<ClothingItem>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    func matchingPhoto(_ photo: Data, excluding itemID: UUID?) throws -> ClothingItem? {
        try allItems().first { item in
            guard item.id != itemID else { return false }
            let url = images.url(for: item.imagePath)
            guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == photo.count else { return false }
            return (try? Data(contentsOf: url, options: .mappedIfSafe)) == photo
        }
    }

    func save(_ draft: ClothingDraft, photo: ClothingPhoto?, editing item: ClothingItem?) throws {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let color = draft.primaryColor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !color.isEmpty, photo != nil || item != nil else { throw WardrobeError.missingDetails }
        let oldPaths = [item?.imagePath, item?.cutoutPath].compactMap { $0 }
        var writtenPaths: [String] = []
        do {
            var originalPath = item?.imagePath ?? ""
            var cutoutPath = item?.cutoutPath
            if let photo {
                originalPath = try images.write(photo.original, extension: "jpg")
                writtenPaths.append(originalPath)
                cutoutPath = nil
                if let cutout = photo.cutout {
                    let path = try images.write(cutout, extension: "png")
                    writtenPaths.append(path)
                    cutoutPath = path
                }
            }
            let record = item ?? ClothingItem(name: name, category: draft.category, primaryColor: color, imagePath: originalPath)
            if item == nil { context.insert(record) }
            record.name = name
            record.primaryColor = color
            record.category = draft.category
            record.secondaryColors = draft.secondaryColors.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            record.style = draft.style
            record.seasons = Season.allCases.filter(draft.seasons.contains)
            record.itemDescription = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
            record.imagePath = originalPath
            record.cutoutPath = cutoutPath
            try context.save()
        } catch {
            context.rollback()
            writtenPaths.forEach(images.remove)
            throw error
        }
        if photo != nil { oldPaths.forEach(images.remove) }
    }

    func delete(_ item: ClothingItem) throws {
        let paths = [item.imagePath, item.cutoutPath].compactMap { $0 }
        for outfit in item.outfits { outfit.outfitDescription = "" }
        context.delete(item)
        try commit()
        paths.forEach(images.remove)
    }

    func toggleFavorite(_ item: ClothingItem) throws {
        item.isFavorite.toggle()
        try commit()
    }

    private func commit() throws {
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }
}
