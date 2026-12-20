import CoreGraphics
import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import AI_Wardrobe

@MainActor
struct WardrobeTransferTests {
    @Test func roundTripPreservesPhotosOutfitsAndHistoryAndSkipsDuplicates() async throws {
        let source = try Store()
        let destination = try Store()
        defer {
            source.cleanup()
            destination.cleanup()
        }
        let dress = try source.addClothing(.dresses, cutout: true)
        let shoes = try source.addClothing(.shoes)
        let outfit = try source.outfits.saveManual(
            OutfitSuggestion(name: "Evening", clothingIDs: [dress.id, shoes.id], explanation: "Dinner"),
            occasion: .dinner, favorite: true
        )
        let date = try Date("2026-12-16T12:00:00Z", strategy: .iso8601)
        try source.outfits.recordWear(of: outfit, on: date, timeZone: .gmt)
        let future = Date.now.addingTimeInterval(172_800)
        try source.outfits.planOutfit(outfit, on: future, timeZone: .gmt)
        try source.outfits.planOutfit(clothingIDs: [dress.id], on: future, timeZone: .gmt)

        let file = try await source.transfer.export()
        defer { file.remove() }
        let preview = try await destination.transfer.prepareImport(from: file.url)
        defer { preview.file.remove() }

        #expect(preview.manifest.clothing.count == 2)
        #expect(try destination.clothing.allItems().isEmpty)
        let imported = try await destination.transfer.importWardrobe(preview)
        #expect(imported.clothing == 2)
        #expect(imported.outfits == 1)
        #expect(imported.history == 1)
        #expect(imported.plans == 2)
        #expect(imported.skipped == 0)

        let importedDress = try #require(destination.clothing.allItems().first { $0.id == dress.id })
        #expect(importedDress.name == dress.name)
        #expect(importedDress.style == dress.style)
        #expect(importedDress.seasons == dress.seasons)
        #expect(importedDress.isFavorite)
        #expect(importedDress.createdAt == dress.createdAt)
        let importedOriginal = try Data(contentsOf: destination.images.url(for: importedDress.imagePath))
        let original = try Data(contentsOf: source.images.url(for: dress.imagePath))
        #expect(importedOriginal == original)
        let importedCutoutPath = try #require(importedDress.cutoutPath)
        let sourceCutoutPath = try #require(dress.cutoutPath)
        let importedCutout = try Data(contentsOf: destination.images.url(for: importedCutoutPath))
        #expect(importedCutout == (try Data(contentsOf: source.images.url(for: sourceCutoutPath))))

        let restoredOutfit = try #require(destination.context.fetch(FetchDescriptor<Outfit>()).first)
        #expect(restoredOutfit.id == outfit.id)
        #expect(restoredOutfit.occasion == .dinner)
        #expect(restoredOutfit.isFavorite)
        #expect(Set(restoredOutfit.clothingItems.map(\.id)) == [dress.id, shoes.id])
        let entry = try #require(destination.context.fetch(FetchDescriptor<OutfitWear>()).first)
        #expect(entry.dayKey == 20261216)
        #expect(entry.outfitID == outfit.id)
        #expect(Set(entry.clothingIDs) == [dress.id, shoes.id])

        let storedPlans = try destination.context.fetch(FetchDescriptor<OutfitPlan>())
        let plan = try #require(storedPlans.first { $0.clothingIDs == nil })
        #expect(storedPlans.contains { $0.clothingIDs == [dress.id] })
        #expect(plan.outfitID == outfit.id)
        #expect(plan.dayKey == OutfitWear.dayKey(for: future, timeZone: .gmt))

        importedDress.name = "Local Edit"
        try destination.context.save()
        let repeated = try await destination.transfer.importWardrobe(preview)
        #expect(repeated.clothing == 0)
        #expect(repeated.outfits == 0)
        #expect(repeated.history == 0)
        #expect(repeated.plans == 0)
        #expect(repeated.skipped == 6)
        #expect(importedDress.name == "Local Edit")
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.images.directory.path).count == 3)
    }

    @Test func truncatedBackupIsRejectedBeforeImport() async throws {
        let source = try Store()
        defer { source.cleanup() }
        _ = try source.addClothing(.shirts)
        let file = try await source.transfer.export()
        defer { file.remove() }
        let data = try Data(contentsOf: file.url)
        try Data(data.dropLast()).write(to: file.url, options: .atomic)

        await #expect(throws: WardrobeArchiveError.invalidFile) {
            _ = try await source.transfer.prepareImport(from: file.url)
        }
    }

    @Test func corruptPhotoDoesNotLeaveRecordsOrPreviouslyStagedPhotos() async throws {
        let source = try Store()
        let destination = try Store()
        defer {
            source.cleanup()
            destination.cleanup()
        }
        _ = try source.addClothing(.shirts)
        _ = try source.addClothing(.shoes)
        let file = try await source.transfer.export()
        defer { file.remove() }
        let original = try await source.transfer.prepareImport(from: file.url)
        defer { original.file.remove() }
        let first = try #require(original.manifest.clothing.first)
        var data = try Data(contentsOf: file.url)
        let secondPhoto = Int(original.payloadOffset) + first.photoSize + first.cutoutSize
        data[secondPhoto] = 0
        try data.write(to: file.url, options: .atomic)
        let damaged = try await destination.transfer.prepareImport(from: file.url)
        defer { damaged.file.remove() }

        await #expect(throws: WardrobeArchiveError.invalidFile) {
            _ = try await destination.transfer.importWardrobe(damaged)
        }
        #expect(try destination.clothing.allItems().isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: destination.images.directory.path).isEmpty)
    }
}

@MainActor
private struct Store {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    var images: LocalImageStorage { LocalImageStorage(directory: directory) }
    var clothing: SwiftDataClothingRepository { SwiftDataClothingRepository(context: context, images: images) }
    var outfits: SwiftDataOutfitRepository { SwiftDataOutfitRepository(context: context, clothing: clothing) }
    var transfer: WardrobeTransferService { WardrobeTransferService(context: context, images: images) }

    init() throws {
        let schema = Schema([ClothingItem.self, Outfit.self, OutfitWear.self, OutfitPlan.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
    }

    func addClothing(_ category: ClothingCategory, cutout: Bool = false) throws -> ClothingItem {
        let canvas = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        canvas.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = try #require(canvas.makeImage())
        let photo = try ClothingPhoto(
            original: PhotoEncoding.encode(image, type: .jpeg),
            cutout: cutout ? PhotoEncoding.encode(image, type: .png) : nil
        )
        var draft = ClothingDraft()
        draft.name = category.rawValue
        draft.category = category
        draft.primaryColor = "Blue"
        draft.style = .smartCasual
        draft.seasons = [.winter]
        try clothing.save(draft, photo: photo, editing: nil)
        let item = try #require(clothing.allItems().first { $0.category == category })
        try clothing.toggleFavorite(item)
        return item
    }

    func cleanup() { try? FileManager.default.removeItem(at: directory) }
}
