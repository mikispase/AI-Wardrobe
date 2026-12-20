import Foundation
import SwiftData

struct WardrobeImportResult {
    var clothing = 0
    var outfits = 0
    var history = 0
    var plans = 0
    var skipped = 0
}

@MainActor
struct WardrobeTransferService {
    let context: ModelContext
    let images: LocalImageStorage

    func export() async throws -> WardrobeArchiveFile {
        let clothing = try context.fetch(FetchDescriptor<ClothingItem>())
        let outfits = try context.fetch(FetchDescriptor<Outfit>())
        let history = try context.fetch(FetchDescriptor<OutfitWear>())
        let plans = try context.fetch(FetchDescriptor<OutfitPlan>())
        let manifest = WardrobeArchiveManifest(
            clothing: clothing.map { item in
                .init(
                    id: item.id, name: item.name, category: item.category, primaryColor: item.primaryColor,
                    secondaryColors: item.secondaryColors, style: item.style, seasons: item.seasons,
                    description: item.itemDescription, favorite: item.isFavorite, createdAt: item.createdAt,
                    hasEnglishAnalysis: item.hasEnglishAnalysis
                )
            },
            outfits: outfits.map { outfit in
                .init(
                    id: outfit.id, name: outfit.name, clothingIDs: outfit.clothingItems.map(\.id),
                    occasion: outfit.occasion, description: outfit.outfitDescription,
                    favorite: outfit.isFavorite, createdAt: outfit.createdAt
                )
            },
            history: history.map { entry in
                .init(
                    outfitID: entry.outfitID, name: entry.outfitName, clothingIDs: entry.clothingIDs,
                    clothingNames: entry.clothingNames, dayKey: entry.dayKey, recordedAt: entry.recordedAt
                )
            },
            plans: plans.map {
                .init(
                    outfitID: $0.outfitID, dayKey: $0.dayKey, createdAt: $0.createdAt,
                    clothingIDs: $0.clothingIDs, clothingNames: $0.clothingNames
                )
            }
        )
        let sources = Dictionary(uniqueKeysWithValues: clothing.map { item in
            (item.id, WardrobeArchivePhotos(original: images.url(for: item.imagePath), cutout: item.cutoutPath.map(images.url(for:))))
        })
        let file = try await archiveTask { try WardrobeArchive.export(manifest, photos: sources) }
        if Task.isCancelled { file.remove() }
        try Task.checkCancellation()
        return file
    }

    func prepareImport(from url: URL) async throws -> WardrobeImportPreview {
        let preview = try await archiveTask { try WardrobeArchive.prepareImport(from: url) }
        if Task.isCancelled { preview.file.remove() }
        try Task.checkCancellation()
        return preview
    }

    func importWardrobe(_ preview: WardrobeImportPreview) async throws -> WardrobeImportResult {
        let existing = Set(try context.fetch(FetchDescriptor<ClothingItem>()).map(\.id))
        let incoming = Set(preview.manifest.clothing.map(\.id)).subtracting(existing)
        let directory = images.directory
        let restored = try await archiveTask {
            try WardrobeArchive.restorePhotos(from: preview, adding: incoming, destination: directory)
        }
        var used = Set<UUID>()
        var committed = false
        defer {
            for (id, files) in restored where !committed || !used.contains(id) {
                images.remove(files.original.lastPathComponent)
                if let cutout = files.cutout { images.remove(cutout.lastPathComponent) }
            }
        }
        try Task.checkCancellation()

        let result: WardrobeImportResult
        do {
            result = try insertRecords(preview.manifest, photos: restored, used: &used)
            try context.save()
            committed = true
        } catch {
            context.rollback()
            throw error
        }
        return result
    }

    private func insertRecords(
        _ manifest: WardrobeArchiveManifest, photos: [UUID: WardrobeArchivePhotos], used: inout Set<UUID>
    ) throws -> WardrobeImportResult {
        var clothing = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<ClothingItem>()).map { ($0.id, $0) })
        let outfits = Set(try context.fetch(FetchDescriptor<Outfit>()).map(\.id))
        let history = Set(try context.fetch(FetchDescriptor<OutfitWear>()).map(\.key))
        let plans = Set(try context.fetch(FetchDescriptor<OutfitPlan>()).map(\.key))
        var result = WardrobeImportResult()

        for record in manifest.clothing {
            guard clothing[record.id] == nil else {
                result.skipped += 1
                continue
            }
            guard let photo = photos[record.id] else { throw WardrobeArchiveError.photoUnavailable }
            let item = ClothingItem(
                name: record.name, category: record.category, primaryColor: record.primaryColor,
                imagePath: photo.original.lastPathComponent
            )
            item.id = record.id
            item.secondaryColors = record.secondaryColors
            item.style = record.style
            item.seasons = record.seasons
            item.itemDescription = record.description
            item.hasEnglishAnalysis = record.hasEnglishAnalysis
            item.cutoutPath = photo.cutout?.lastPathComponent
            item.isFavorite = record.favorite
            item.createdAt = record.createdAt
            context.insert(item)
            clothing[record.id] = item
            used.insert(record.id)
            result.clothing += 1
        }
        for record in manifest.outfits {
            guard !outfits.contains(record.id) else {
                result.skipped += 1
                continue
            }
            let items = record.clothingIDs.compactMap { clothing[$0] }
            guard items.count == record.clothingIDs.count else { throw WardrobeArchiveError.invalidFile }
            let outfit = Outfit(
                name: record.name, clothingItems: items, occasion: record.occasion,
                outfitDescription: record.description, isFavorite: record.favorite
            )
            outfit.id = record.id
            outfit.createdAt = record.createdAt
            context.insert(outfit)
            result.outfits += 1
        }
        for record in manifest.history {
            let key = OutfitWear.entryKey(outfitID: record.outfitID, dayKey: record.dayKey)
            guard !history.contains(key) else {
                result.skipped += 1
                continue
            }
            context.insert(OutfitWear(
                outfitID: record.outfitID, name: record.name, clothingIDs: record.clothingIDs,
                clothingNames: record.clothingNames, dayKey: record.dayKey, recordedAt: record.recordedAt
            ))
            result.history += 1
        }
        for record in manifest.plans ?? [] {
            let key = OutfitWear.entryKey(outfitID: record.outfitID, dayKey: record.dayKey)
            guard !plans.contains(key) else {
                result.skipped += 1
                continue
            }
            context.insert(OutfitPlan(
                outfitID: record.outfitID, dayKey: record.dayKey, createdAt: record.createdAt,
                clothingIDs: record.clothingIDs, clothingNames: record.clothingNames
            ))
            result.plans += 1
        }
        return result
    }
}

private nonisolated func archiveTask<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
    let worker = Task.detached(priority: .userInitiated, operation: work)
    return try await withTaskCancellationHandler {
        try await worker.value
    } onCancel: {
        worker.cancel()
    }
}
