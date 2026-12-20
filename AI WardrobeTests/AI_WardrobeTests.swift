import Foundation
import SwiftData
import Testing
@testable import AI_Wardrobe

@MainActor
struct WardrobeRepositoryTests {
    @Test func addingWearHistoryPreservesAnExistingWardrobeStore() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Wardrobe.store")
        let previousSchema = Schema([ClothingItem.self, Outfit.self])
        do {
            let store = try ModelContainer(
                for: previousSchema,
                configurations: [ModelConfiguration(schema: previousSchema, url: url, cloudKitDatabase: .none)]
            )
            let dress = garment(.dresses)
            let shoes = garment(.shoes)
            store.mainContext.insert(dress)
            store.mainContext.insert(shoes)
            store.mainContext.insert(Outfit(
                name: "Earlier Outfit", clothingItems: [dress, shoes], occasion: .casual, outfitDescription: ""
            ))
            try store.mainContext.save()
        }
        let schema = Schema([ClothingItem.self, Outfit.self, OutfitWear.self, OutfitPlan.self])
        let upgraded = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
        let stored = try #require(upgraded.mainContext.fetch(FetchDescriptor<Outfit>()).first)
        #expect(stored.name == "Earlier Outfit")
        #expect(stored.clothingItems.count == 2)
        #expect(try upgraded.mainContext.fetchCount(FetchDescriptor<OutfitWear>()) == 0)
    }

    @Test func remembersWhatWasWornWhenASavedOutfitIsEditedOrDeleted() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let jacket = try fixture.insert(.jackets)
        let outfit = try fixture.saveOutfit([dress, shoes])
        let when = try Date("2026-12-19T23:30:00Z", strategy: .iso8601)
        let local = try #require(TimeZone(secondsFromGMT: 3600))
        try fixture.outfits.recordWear(of: outfit, on: when, timeZone: local)
        try fixture.outfits.recordWear(of: outfit, on: when.addingTimeInterval(120), timeZone: local)

        let edit = OutfitSuggestion(name: "Updated", clothingIDs: [dress.id, shoes.id, jacket.id], explanation: "")
        try fixture.outfits.update(outfit, with: edit, occasion: .casual, favorite: false)
        try fixture.outfits.delete(outfit)

        let entries = try fixture.container.mainContext.fetch(FetchDescriptor<OutfitWear>())
        #expect(entries.count == 1)
        let entry = try #require(entries.first)
        #expect(entry.dayKey == 20261220)
        #expect(entry.outfitName == "Outfit")
        #expect(Set(entry.clothingIDs) == [dress.id, shoes.id])
    }

    @Test func undoRemovesOnlyTheSelectedDayAndOutfit() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let outfit = try fixture.saveOutfit([fixture.insert(.dresses), fixture.insert(.shoes)])
        let firstDay = try Date("2026-12-19T12:00:00Z", strategy: .iso8601)
        let secondDay = firstDay.addingTimeInterval(86_400)
        try fixture.outfits.recordWear(of: outfit, on: firstDay, timeZone: .gmt)
        try fixture.outfits.recordWear(of: outfit, on: secondDay, timeZone: .gmt)
        try fixture.outfits.removeWear(of: outfit, on: secondDay, timeZone: .gmt)
        let entries = try fixture.container.mainContext.fetch(FetchDescriptor<OutfitWear>())
        #expect(entries.map(\.dayKey) == [20261219])
    }

    @Test func editsCalendarDateAndOutfitAndDeletesOnlyTheEntry() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let coat = try fixture.insert(.coats)
        let original = try fixture.saveOutfit([dress, shoes])
        let replacement = try fixture.saveOutfit([dress, shoes, coat])
        let first = try Date("2026-12-18T12:00:00Z", strategy: .iso8601)
        let second = first.addingTimeInterval(86_400)
        try fixture.outfits.recordWear(of: original, on: first, timeZone: .gmt)
        let context = fixture.container.mainContext
        let entry = try #require(context.fetch(FetchDescriptor<OutfitWear>()).first)

        try fixture.outfits.updateWear(entry, on: second, timeZone: .gmt, replacementID: replacement.id)

        #expect(try context.fetchCount(FetchDescriptor<OutfitWear>()) == 1)
        #expect(entry.dayKey == 20261219)
        #expect(entry.outfitID == replacement.id)
        #expect(Set(entry.clothingIDs) == [dress.id, shoes.id, coat.id])

        try fixture.outfits.deleteWear(entry)
        #expect(try context.fetchCount(FetchDescriptor<OutfitWear>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Outfit>()) == 2)
    }

    @Test func calendarEditRejectsAnOutfitThatIsAlreadyLoggedOnTheTargetDay() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let outfit = try fixture.saveOutfit([fixture.insert(.dresses), fixture.insert(.shoes)])
        let first = try Date("2026-12-18T12:00:00Z", strategy: .iso8601)
        let second = first.addingTimeInterval(86_400)
        try fixture.outfits.recordWear(of: outfit, on: first, timeZone: .gmt)
        try fixture.outfits.recordWear(of: outfit, on: second, timeZone: .gmt)
        let entries = try fixture.container.mainContext.fetch(FetchDescriptor<OutfitWear>())
        let entry = try #require(entries.first { $0.dayKey == 20261218 })

        #expect(throws: WearEntryError.alreadyLogged) {
            try fixture.outfits.updateWear(entry, on: second, timeZone: .gmt, replacementID: nil)
        }
        #expect(Set(entries.map(\.dayKey)) == [20261218, 20261219])
    }

    @Test func recordsSelectedClothingPhotosWithoutCreatingASavedOutfit() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let tee = try fixture.insert(.tShirts)
        let accessory = try fixture.insert(.accessories)
        let ids: Set<UUID> = [tee.id, accessory.id]
        let date = try Date("2026-12-16T12:00:00Z", strategy: .iso8601)
        try fixture.outfits.recordWear(clothingIDs: ids, on: date, timeZone: .gmt)
        #expect(throws: WearEntryError.alreadyLogged) {
            try fixture.outfits.recordWear(clothingIDs: ids, on: date, timeZone: .gmt)
        }
        #expect(throws: WardrobeError.itemRemoved) {
            try fixture.outfits.recordWear(clothingIDs: [tee.id, UUID()], on: date, timeZone: .gmt)
        }

        let context = fixture.container.mainContext
        let entries = try context.fetch(FetchDescriptor<OutfitWear>())
        #expect(entries.count == 1)
        let recorded = try #require(entries.first)
        #expect(recorded.dayKey == 20261216)
        #expect(Set(recorded.clothingIDs) == ids)
        #expect(Set(recorded.clothingNames) == [tee.name, accessory.name])
        #expect(try context.fetchCount(FetchDescriptor<Outfit>()) == 0)
    }

    @Test func recentHistoryUsesTheLastSevenLocalCalendarDays() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let shoes = try fixture.insert(.shoes)
        let older = try fixture.saveOutfit([fixture.insert(.dresses), shoes])
        let included = try fixture.saveOutfit([fixture.insert(.shirts), fixture.insert(.trousers), shoes])
        let future = try fixture.saveOutfit([fixture.insert(.skirts), fixture.insert(.sweaters), shoes])
        let date = try Date("2026-12-20T01:00:00Z", strategy: .iso8601)
        try fixture.outfits.recordWear(of: older, on: date.addingTimeInterval(-7 * 86_400), timeZone: .gmt)
        try fixture.outfits.recordWear(of: included, on: date.addingTimeInterval(-6 * 86_400), timeZone: .gmt)
        try fixture.outfits.recordWear(of: future, on: date.addingTimeInterval(86_400), timeZone: .gmt)
        #expect(try fixture.outfits.recentOutfits(endingOn: date, timeZone: .gmt) == [Set(included.clothingItems.map(\.id))])
    }

    @Test func savesGeneratedOutfitAndWearEntryTogether() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let context = fixture.container.mainContext
        let date = try Date("2026-12-19T23:30:00Z", strategy: .iso8601)
        let zone = try #require(TimeZone(secondsFromGMT: 3600))
        var suggestion = OutfitSuggestion(name: "Generated Look", clothingIDs: [dress.id], explanation: "")

        #expect(throws: WardrobeAIError.self) {
            try fixture.outfits.save(suggestion, preferences: OutfitPreferences(), favorite: true, wornOn: date, timeZone: zone)
        }
        #expect(try context.fetchCount(FetchDescriptor<Outfit>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<OutfitWear>()) == 0)

        suggestion.clothingIDs.append(shoes.id)
        let saved = try fixture.outfits.save(
            suggestion, preferences: OutfitPreferences(), favorite: true, wornOn: date, timeZone: zone
        )
        let entry = try #require(context.fetch(FetchDescriptor<OutfitWear>()).first)
        #expect(entry.outfitID == saved.id)
        #expect(entry.dayKey == 20261220)
        #expect(Set(entry.clothingIDs) == [dress.id, shoes.id])
        #expect(saved.isFavorite)
        _ = try fixture.outfits.save(suggestion, preferences: OutfitPreferences(), favorite: false)
        #expect(try context.fetchCount(FetchDescriptor<OutfitWear>()) == 1)
    }

    @Test func editsPlanWithoutChangingItsSavedOutfit() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let replacement = try fixture.insert(.jackets)
        let outfit = try fixture.saveOutfit([dress, shoes])
        let context = fixture.container.mainContext
        let first = Date.now.addingTimeInterval(172_800)
        let second = first.addingTimeInterval(172_800)
        try fixture.outfits.planOutfit(outfit, on: first, timeZone: .gmt)
        let plan = try #require(context.fetch(FetchDescriptor<OutfitPlan>()).first)
        let originalKey = plan.key

        try fixture.outfits.planOutfit(outfit, on: second, timeZone: .gmt)
        #expect(throws: OutfitPlanError.alreadyPlanned) {
            try fixture.outfits.updatePlan(plan, on: second, timeZone: .gmt, replacementIDs: nil)
        }
        #expect(plan.key == originalKey)

        let ids: Set<UUID> = [dress.id, shoes.id, replacement.id]
        try fixture.outfits.updatePlan(plan, on: second, timeZone: .gmt, replacementIDs: ids)
        #expect(plan.outfitID != outfit.id)
        #expect(plan.dayKey == OutfitWear.dayKey(for: second, timeZone: .gmt))
        #expect(Set(plan.clothingIDs ?? []) == ids)
        #expect(Set(outfit.clothingItems.map(\.id)) == [dress.id, shoes.id])
        #expect(try context.fetchCount(FetchDescriptor<OutfitPlan>()) == 2)

        try fixture.outfits.markPlanWorn(plan, now: second, timeZone: .gmt)
        let entry = try #require(context.fetch(FetchDescriptor<OutfitWear>()).first)
        #expect(Set(entry.clothingIDs) == ids)
    }

    @Test func homeShowsSavedPlansForTodayAndTomorrow() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let item = try fixture.insert(.dresses)
        let now = Date.now
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let later = try #require(calendar.date(byAdding: .day, value: 2, to: now))
        for date in [now, tomorrow, later] {
            try fixture.outfits.planOutfit(clothingIDs: [item.id], on: date, timeZone: .gmt)
        }

        let context = fixture.container.mainContext
        let plans = try context.fetch(FetchDescriptor<OutfitPlan>())
        let upcoming = HomeViewModel.upcomingPlans(plans, on: now, calendar: calendar)
        #expect(upcoming.today.map(\.dayKey) == [OutfitWear.dayKey(for: now, timeZone: .gmt)])
        #expect(upcoming.tomorrow.map(\.dayKey) == [OutfitWear.dayKey(for: tomorrow, timeZone: .gmt)])
        #expect(try context.fetchCount(FetchDescriptor<OutfitWear>()) == 0)
    }

    @Test func convertsAPlannedOutfitToWearHistoryOnItsScheduledDay() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let outfit = try fixture.saveOutfit([fixture.insert(.dresses), fixture.insert(.shoes)])
        let now = Date()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: now))
        let context = fixture.container.mainContext

        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: now))
        #expect(throws: OutfitPlanError.pastDate) {
            try fixture.outfits.planOutfit(outfit, on: yesterday, timeZone: .gmt)
        }
        try fixture.outfits.planOutfit(outfit, on: tomorrow, timeZone: .gmt)
        try fixture.outfits.planOutfit(outfit, on: tomorrow, timeZone: .gmt)
        let plans = try context.fetch(FetchDescriptor<OutfitPlan>())
        #expect(plans.count == 1)
        #expect(try fixture.outfits.recentOutfits(endingOn: tomorrow, timeZone: .gmt).isEmpty)
        let plan = try #require(plans.first)

        #expect(throws: OutfitPlanError.tooEarly) {
            try fixture.outfits.markPlanWorn(plan, now: now, timeZone: .gmt)
        }
        try fixture.outfits.markPlanWorn(plan, now: tomorrow, timeZone: .gmt)
        #expect(try context.fetchCount(FetchDescriptor<OutfitPlan>()) == 0)
        let entry = try #require(context.fetch(FetchDescriptor<OutfitWear>()).first)
        #expect(entry.outfitID == outfit.id)
        #expect(entry.dayKey == OutfitWear.dayKey(for: tomorrow, timeZone: .gmt))
    }

    @Test func plansSelectedClothesAndRecordsThemWithoutASavedOutfit() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let shirt = try fixture.insert(.shirts)
        let trousers = try fixture.insert(.trousers)
        let ids: Set<UUID> = [shirt.id, trousers.id]
        let future = Date.now.addingTimeInterval(172_800)
        let context = fixture.container.mainContext

        try fixture.outfits.planOutfit(clothingIDs: ids, on: future, timeZone: .gmt)
        try fixture.outfits.planOutfit(clothingIDs: ids, on: future, timeZone: .gmt)
        let plans = try context.fetch(FetchDescriptor<OutfitPlan>())
        #expect(plans.count == 1)
        let plan = try #require(plans.first)
        #expect(Set(plan.clothingIDs ?? []) == ids)
        #expect(try context.fetchCount(FetchDescriptor<Outfit>()) == 0)

        try fixture.outfits.markPlanWorn(plan, now: future, timeZone: .gmt)
        let entry = try #require(context.fetch(FetchDescriptor<OutfitWear>()).first)
        #expect(Set(entry.clothingIDs) == ids)
        #expect(try context.fetchCount(FetchDescriptor<OutfitPlan>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Outfit>()) == 0)
    }

    @Test func createsEditsFavoritesAndDeletesClothing() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        var draft = ClothingDraft()
        draft.name = " Gray Tee "
        draft.category = .tShirts
        draft.primaryColor = "Gray"
        draft.secondaryColors = "White, Black"
        draft.seasons = [.summer, .autumn]
        try fixture.clothing.save(draft, photo: fixture.photo, editing: nil)

        let item = try #require(fixture.clothing.allItems().first)
        let original = fixture.images.url(for: item.imagePath)
        let cutout = fixture.images.url(for: try #require(item.cutoutPath))
        #expect(item.name == "Gray Tee")
        #expect(item.secondaryColors == ["White", "Black"])
        #expect(item.seasons == [.summer, .autumn])
        #expect(try Data(contentsOf: original) == fixture.photo.original)

        draft.name = "Weekend Tee"
        try fixture.clothing.save(draft, photo: nil, editing: item)
        try fixture.clothing.toggleFavorite(item)
        let edited = try #require(fixture.clothing.allItems().first)
        #expect(edited.name == "Weekend Tee")
        #expect(edited.isFavorite)
        #expect(fixture.images.url(for: edited.imagePath) == original)

        try fixture.clothing.delete(edited)
        #expect(try fixture.clothing.allItems().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: original.path))
        #expect(!FileManager.default.fileExists(atPath: cutout.path))
    }

    @Test func detectsExistingOriginalWithoutMatchingDifferentPhotosOrTheEditedItem() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let existing = try fixture.insert(.shirts)

        #expect(try fixture.clothing.matchingPhoto(fixture.photo.original, excluding: nil)?.id == existing.id)
        #expect(try fixture.clothing.matchingPhoto(fixture.photo.original, excluding: existing.id) == nil)
        #expect(try fixture.clothing.matchingPhoto(Data([99]), excluding: nil) == nil)
        #expect(try fixture.clothing.matchingPhoto(try #require(fixture.photo.cutout), excluding: nil) == nil)

        let duplicate = try fixture.insert(.tShirts)
        #expect(try fixture.clothing.matchingPhoto(fixture.photo.original, excluding: duplicate.id)?.id == existing.id)
        #expect(try fixture.clothing.allItems().count == 2)
    }

    @Test func deletingClothingPreservesRelatedAndUnrelatedOutfits() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let tee = try fixture.insert(.tShirts)
        let dress = try fixture.insert(.dresses)
        let jeans = try fixture.insert(.jeans)
        let shoes = try fixture.insert(.shoes)
        let related = try fixture.saveOutfit([tee, jeans, shoes])
        let unrelated = try fixture.saveOutfit([dress, shoes])

        try fixture.clothing.delete(tee)
        let stored = try fixture.container.mainContext.fetch(FetchDescriptor<Outfit>())
        #expect(Set(stored.map(\.id)) == [related.id, unrelated.id])
        #expect(Set(related.clothingItems.map(\.id)) == [jeans.id, shoes.id])
        #expect(Set(unrelated.clothingItems.map(\.id)) == [dress.id, shoes.id])
        try fixture.outfits.delete(related)
        #expect(Set(try fixture.clothing.allItems().map(\.id)) == [jeans.id, shoes.id, dress.id])
    }

    @Test func partialImageWriteLeavesExistingClothingAndOriginalPhotoIntact() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let existing = try fixture.insert(.shirts)
        let imagePath = existing.imagePath
        let fault = FailingCutoutStorage(storage: fixture.images)
        let repository = SwiftDataClothingRepository(context: fixture.container.mainContext, images: fault)
        var draft = ClothingDraft(item: existing)
        draft.name = "Edited"
        #expect(throws: TestFailure.write) {
            try repository.save(draft, photo: fixture.photo, editing: existing)
        }
        #expect(existing.name == ClothingCategory.shirts.rawValue)
        #expect(existing.imagePath == imagePath)
        let files = try FileManager.default.contentsOfDirectory(atPath: fixture.directory.path)
        #expect(Set(files) == Set([imagePath, try #require(existing.cutoutPath)]))
    }

    @Test func failedMetadataCommitRemovesNewImages() throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = Schema([ClothingItem.self, Outfit.self, OutfitWear.self, OutfitPlan.self])
        let storeURL = directory.appending(path: "Test.store")
        let writable = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        do {
            let store = try ModelContainer(for: schema, configurations: [writable])
            store.mainContext.insert(garment(.shirts))
            try store.mainContext.save()
        }
        let readOnly = ModelConfiguration(schema: schema, url: storeURL, allowsSave: false, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [readOnly])
        let images = LocalImageStorage(directory: directory.appending(path: "Images"))
        let repository = SwiftDataClothingRepository(context: container.mainContext, images: images)
        var draft = ClothingDraft()
        draft.name = "Oxford"
        draft.primaryColor = "Blue"
        #expect(throws: (any Error).self) {
            try repository.save(draft, photo: ClothingPhoto(original: Data([1]), cutout: Data([2])), editing: nil)
        }
        #expect(try repository.allItems().map(\.name) == [ClothingCategory.shirts.rawValue])
        #expect(try FileManager.default.contentsOfDirectory(atPath: images.directory.path).isEmpty)
    }

    @Test func savesAManualOutfitWithoutUsingGenerationPreferences() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        dress.seasons = [.summer]
        let shoes = try fixture.insert(.shoes)

        let suggestion = OutfitSuggestion(
            name: "  Dinner Look  ", clothingIDs: [dress.id, shoes.id], explanation: "My notes"
        )
        let outfit = try fixture.outfits.saveManual(suggestion, occasion: .formal, favorite: true)

        #expect(outfit.name == "Dinner Look")
        #expect(outfit.occasion == .formal)
        #expect(outfit.outfitDescription == "My notes")
        #expect(outfit.isFavorite)
        #expect(Set(outfit.clothingItems.map(\.id)) == [dress.id, shoes.id])
        #expect(try fixture.container.mainContext.fetchCount(FetchDescriptor<Outfit>()) == 1)
    }

    @Test func rejectsIncompleteManualOutfitsAndRemovedItems() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)

        var suggestion = OutfitSuggestion(name: "Outfit", clothingIDs: [dress.id], explanation: "")
        #expect(throws: ManualOutfitError.incompleteOutfit) {
            try fixture.outfits.saveManual(suggestion, occasion: .casual, favorite: false)
        }

        suggestion.clothingIDs.append(shoes.id)
        try fixture.clothing.delete(shoes)
        #expect(throws: WardrobeError.itemRemoved) {
            try fixture.outfits.saveManual(suggestion, occasion: .casual, favorite: false)
        }
        #expect(try fixture.container.mainContext.fetchCount(FetchDescriptor<Outfit>()) == 0)
    }

    @Test func editsTheSavedOutfitInPlaceAndRejectsAnInvalidReplacement() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let jacket = try fixture.insert(.jackets)
        let outfit = try fixture.saveOutfit([dress, shoes])
        let outfitID = outfit.id
        let createdAt = outfit.createdAt

        let incomplete = OutfitSuggestion(name: "Incomplete", clothingIDs: [dress.id], explanation: "")
        #expect(throws: ManualOutfitError.incompleteOutfit) {
            try fixture.outfits.update(outfit, with: incomplete, occasion: .sport, favorite: false)
        }
        #expect(outfit.name == "Outfit")
        #expect(Set(outfit.clothingItems.map(\.id)) == [dress.id, shoes.id])

        let edit = OutfitSuggestion(name: " With a jacket ", clothingIDs: [dress.id, shoes.id, jacket.id], explanation: "Bring a layer")
        try fixture.outfits.update(outfit, with: edit, occasion: .dinner, favorite: true)

        let saved = try fixture.container.mainContext.fetch(FetchDescriptor<Outfit>())
        #expect(saved.count == 1)
        let updated = try #require(saved.first)
        #expect(updated.id == outfitID)
        #expect(updated.createdAt == createdAt)
        #expect(updated.name == "With a jacket")
        #expect(updated.outfitDescription == "Bring a layer")
        #expect(updated.occasion == .dinner)
        #expect(updated.isFavorite)
        #expect(Set(updated.clothingItems.map(\.id)) == [dress.id, shoes.id, jacket.id])
    }

    @Test func outfitSaveResolvesLiveIDsAndRejectsRemovedClothing() throws {
        let fixture = try RepositoryFixture()
        defer { fixture.cleanup() }
        let dress = try fixture.insert(.dresses)
        let shoes = try fixture.insert(.shoes)
        let draft = OutfitSuggestion(name: "Weekend", clothingIDs: [dress.id, shoes.id], explanation: "A simple combination.")
        _ = try fixture.outfits.save(draft, preferences: OutfitPreferences(), favorite: true)
        try fixture.clothing.delete(shoes)
        #expect(throws: WardrobeError.itemRemoved) {
            _ = try fixture.outfits.save(draft, preferences: OutfitPreferences(), favorite: false)
        }
    }
}

@MainActor
struct OutfitGenerationTests {
    @Test func chatOutfitsKeepEveryRequiredPieceAndExcludeUnwantedShoes() throws {
        let shirt = candidate(.shirts)
        let jeans = candidate(.jeans)
        let sneakers = candidate(.shoes)
        let loafers = candidate(.shoes)
        let jacket = candidate(.jackets)
        let wardrobe = [shirt, jeans, sneakers, loafers, jacket]
        var preferences = OutfitPreferences(weather: .cold)
        preferences.additionalRequiredIDs = [jeans.id, jacket.id]
        preferences.excludedIDs = [sneakers.id]
        preferences.rankValidatedOptions = true

        let shortlist = OutfitRules.shortlist(wardrobe, for: preferences, limit: 8)
        let outfit = try #require(OutfitRules.localSuggestions(from: shortlist, preferences: preferences).first)
        #expect(Set(outfit.clothingIDs) == [shirt.id, jeans.id, loafers.id, jacket.id])
        #expect(!OutfitRules.valid([shirt, jeans, sneakers, jacket], for: preferences))
    }

    @Test func informalMacedonianIsRecognizedAndNormalized() throws {
        let message = "sto nosev vcera"
        #expect(WardrobeChatTranslation.supports("mk"))
        #expect(WardrobeChatTranslation.language(for: message, previous: nil, appLanguage: .english) == "mk")
        #expect(WardrobeChatTranslation.language(for: "Какво ќе биде времето утре?", previous: "en") == "mk")
        #expect(WardrobeChatTranslation.macedonianCyrillic(message) == "што носев вчера")
        #expect(WardrobeChatTranslation.macedonianCyrillic("za disko utre") == "за диско утре")
    }

    @Test func briefChatMessagesUseConversationOrAppLanguage() {
        #expect(WardrobeChatTranslation.language(for: "12", previous: "mk", appLanguage: .english) == "mk")
        #expect(WardrobeChatTranslation.language(for: "12", previous: nil, appLanguage: .macedonian) == "mk")
    }

    @Test func wardrobeSearchMatchesLegacyColorsAndPrimaryOnly() {
        let jacket = ClothingItem(name: "Jacket", category: .jackets, primaryColor: "сива", imagePath: "jacket.jpg")
        jacket.secondaryColors = ["црна", "Black"]
        jacket.isFavorite = true
        var search = WardrobeSearchQuery()
        search.category = .jackets
        search.color = "black"
        search.favoritesOnly = true
        #expect(!search.matches(jacket))
        search.color = "grey"
        #expect(search.matches(jacket))
        search.category = .shoes
        #expect(!search.matches(jacket))
    }

    @Test func wardrobeSearchFindsStandaloneColorPhrases() throws {
        let shirt = ClothingItem(name: "Shirt", category: .shirts, primaryColor: "White", imagePath: "shirt.jpg")
        shirt.secondaryColors = ["Црна боја"]
        for phrase in ["bela boja", "бела боја", "white color", "show me white", "Покажи ми бела боја"] {
            let query = try #require(WardrobeSearchQuery.standaloneSearch(phrase))
            #expect(query.color == "white")
            #expect(query.matches(shirt))
        }
        let count = try #require(WardrobeSearchQuery.standaloneSearch("kolku crni parcinja imam?"))
        #expect(count.countOnly)
        #expect(!count.matches(shirt))
        #expect(WardrobeSearchQuery.standaloneSearch("white shoes") == nil)
        for phrase in [
            "vkupno kolku obleka  imam", "kupno kolku obleki imam", "vkupno kolk obleka iam",
            "Вкупно колку облека имам?", "Колку парчиња облека имам вкупно?"
        ] {
            let query = try #require(WardrobeSearchQuery.standaloneSearch(phrase))
            #expect(query.source == .clothing)
            #expect(query.countOnly)
            #expect(query.color == nil)
        }
    }

    @Test func wardrobeSearchUsesCalendarPeriodsAndRejectsAmbiguousDates() throws {
        let calendar = WardrobeChatDates.calendar(in: .gmt)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        #expect(try WardrobeSearchDates.range(start: "last week", end: nil, now: now, calendar: calendar)
                == 20261207...20261213)
        #expect(try WardrobeSearchDates.range(start: "last month", end: nil, now: now, calendar: calendar)
                == 20261101...20261130)
        #expect(throws: WardrobeSearchError.self) {
            try WardrobeSearchDates.range(start: "12/3", end: nil, now: now, calendar: calendar)
        }
    }

    @Test func wardrobeSearchCountsDistinctWearDays() {
        let id = UUID()
        let entries = [20261212, 20261212, 20261213].map { day in
            OutfitWear(
                outfitID: UUID(), name: "Outfit", clothingIDs: [id], clothingNames: ["Jacket"],
                dayKey: day, recordedAt: .now
            )
        }
        #expect(WardrobeSearchQuery.wearDays(entries)[id] == [20261212, 20261213])
        let prompt = "kolku parcinja crna objeka imam"
        #expect(WardrobeChatTranslation.language(for: prompt, previous: "en") == "mk")
        #expect(WardrobeChatTranslation.macedonianCyrillic(prompt) == "колку парчиња црна облека имам")
    }

    @Test func wardrobeSearchFollowUpPreservesFiltersAndResolvesDate() throws {
        var first = WardrobeSearchIntent(refine: false, countOnly: true, color: "black", start: "12/3")
        let calendar = WardrobeChatDates.calendar(in: .gmt)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        let pending = try WardrobeSearchQuery(first, previous: nil, now: now, calendar: calendar)
        #expect(pending.waitingForDate == .record)
        first = WardrobeSearchIntent(refine: true, countOnly: false, category: "Jackets", start: "yesterday")
        let resolved = try WardrobeSearchQuery(first, previous: pending, now: now, calendar: calendar)
        #expect(resolved.waitingForDate == nil)
        #expect(resolved.color == "black")
        #expect(resolved.category == .jackets)
        #expect(resolved.days == 20261219...20261219)
        #expect(!resolved.countOnly)
    }

    @Test func wardrobeSearchRoutesCommonCountsAndCalendarPrompts() throws {
        let calendar = WardrobeChatDates.calendar(in: .gmt)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        let black = try #require(WardrobeSearchQuery.quickSearch(
            "How many black clothing items do I have?", previous: nil, now: now, calendar: calendar
        ))
        #expect(black.color == "black")
        #expect(black.countOnly)
        let total = try #require(WardrobeSearchQuery.quickSearch(
            "How many clothing items do I have?", previous: black, now: now, calendar: calendar
        ))
        #expect(total.color == nil)
        let jackets = try #require(WardrobeSearchQuery.quickSearch(
            "Show me only jackets", previous: black, now: now, calendar: calendar
        ))
        #expect(jackets.category == .jackets)
        #expect(jackets.color == "black")
        #expect(!jackets.countOnly)
        let plans = try #require(WardrobeSearchQuery.quickSearch(
            "What do I have planned for tomorrow?", previous: total, now: now, calendar: calendar
        ))
        #expect(plans.source == .plans)
        #expect(plans.days == 20261221...20261221)
    }

    @Test func weatherTemperatureBuckets() {
        let cases: [(Double, Weather)] = [
            (-5, .cold), (7.9, .cold), (8, .mild), (16.9, .mild),
            (17, .warm), (26.9, .warm), (27, .hot), (40, .hot)
        ]
        for (celsius, expected) in cases {
            #expect(Weather(apparentCelsius: celsius) == expected)
        }
    }

    @Test func validationKeepsValidCombinationsAndRejectsBadIDsAndDuplicatePieces() {
        let top = candidate(.shirts)
        let bottom = candidate(.jeans)
        let shoes = candidate(.shoes)
        let dress = candidate(.dresses)
        let pieces = [top, bottom, shoes, dress]
        let valid = ids([top, bottom, shoes])
        let responses = [
            raw(["invalid", valid[1], valid[2]]),
            raw([UUID().uuidString, valid[1], valid[2]]),
            raw(valid + [valid[0]]),
            raw(ids([dress, bottom, shoes])),
            raw([valid[0], valid[1]]),
            raw(valid),
            raw(Array(valid.reversed())),
            raw(ids([dress, shoes]))
        ]

        let results = OutfitRules.validate(responses, candidates: pieces, preferences: OutfitPreferences())
        #expect(results.map(\.clothingIDs) == [[top.id, bottom.id, shoes.id], [dress.id, shoes.id]])
    }

    @Test func coldWeatherAndRequiredItemFilterOutUnsuitableCombinations() {
        let shirt = candidate(.shirts)
        let shoes = candidate(.shoes)
        let bottom = candidate(.jeans)
        let jacket = candidate(.jackets)
        let accessory = candidate(.accessories)
        let pieces = [shirt, bottom, shoes, jacket, accessory]
        var preferences = OutfitPreferences(occasion: .casual, weather: .cold)
        preferences.requiredID = accessory.id
        #expect(!OutfitRules.valid([shirt, bottom, shoes, accessory], for: preferences))
        #expect(!OutfitRules.valid([shirt, bottom, shoes, jacket], for: preferences))
        #expect(OutfitRules.valid(pieces, for: preferences))
        preferences.weather = .hot
        #expect(!OutfitRules.valid(pieces, for: preferences))
    }

    @Test func seasonTagsPrioritizeMatchesWithoutBlockingCompleteOutfits() throws {
        let springShirt = garment(.shirts)
        springShirt.seasons = [.spring]
        let autumnShirt = garment(.shirts)
        autumnShirt.seasons = [.autumn]
        let trousers = candidate(.trousers)
        let shoes = candidate(.shoes)
        let preferences = OutfitPreferences(weather: .mild, season: .spring)

        let ranked = OutfitRules.shortlist(
            [WardrobeCandidate(autumnShirt), trousers, shoes, WardrobeCandidate(springShirt)],
            for: preferences, limit: 4
        )
        #expect(ranked.first?.id == springShirt.id)

        let limitedWardrobe = [WardrobeCandidate(autumnShirt), trousers, shoes]
        let shortlist = OutfitRules.shortlist(limitedWardrobe, for: preferences, limit: 4)
        let outfit = try #require(OutfitRules.localSuggestions(from: shortlist, preferences: preferences).first)
        #expect(Set(outfit.clothingIDs) == [autumnShirt.id, trousers.id, shoes.id])
    }

    @Test func shortlistPreservesRequiredPieceAndRareSlots() {
        let pinned = candidate(.accessories)
        let coat = candidate(.coats)
        let jeans = candidate(.jeans)
        let shoes = candidate(.shoes)
        let wardrobe = (0..<250).map { _ in candidate(.shirts) } + [pinned, coat, jeans, shoes]
        let preferences = OutfitPreferences(weather: .cold, requiredID: pinned.id)
        let shortlist = OutfitRules.shortlist(wardrobe, for: preferences, limit: 8)
        #expect(shortlist.count == 8)
        #expect(OutfitRules.valid(Array(shortlist.prefix(5)), for: preferences))
    }

    @Test func workOutfitsExcludeSportPiecesFromCandidatesAndResults() {
        let shirt = candidate(.shirts)
        let trousers = candidate(.trousers)
        let workShoes = candidate(.shoes)
        let trainers = garment(.shoes)
        trainers.style = .sport
        let sportShoes = WardrobeCandidate(trainers)
        let wardrobe = [sportShoes, shirt, trousers, workShoes]
        let preferences = OutfitPreferences(occasion: .work)

        #expect(!OutfitRules.shortlist(wardrobe, for: preferences, limit: 10).contains { $0.id == sportShoes.id })
        let rawSuggestions = [
            raw([shirt.id.uuidString, trousers.id.uuidString, sportShoes.id.uuidString]),
            raw([shirt.id.uuidString, trousers.id.uuidString, workShoes.id.uuidString])
        ]
        let valid = OutfitRules.validate(rawSuggestions, candidates: wardrobe, preferences: preferences)
        #expect(valid.map(\.clothingIDs) == [[shirt.id, trousers.id, workShoes.id]])
        #expect(OutfitRules.localSuggestions(from: wardrobe, preferences: preferences)
            .allSatisfy { !$0.clothingIDs.contains(sportShoes.id) })
        #expect(OutfitRules.eligible(sportShoes, for: OutfitPreferences(occasion: .sport)))
    }

    @Test func offersAnUnwornAlternativeWhenAIRepeatsARecentOutfit() async throws {
        let previousDress = garment(.dresses)
        let otherDress = garment(.dresses)
        let shoes = garment(.shoes)
        let recent = Set([previousDress.id, shoes.id])
        let ai = OutfitAIMock()
        ai.reply = { _, _ in [raw([previousDress.id.uuidString, shoes.id.uuidString])] }
        let model = OutfitGeneratorModel(
            clothing: ClothingMock(items: [previousDress, otherDress, shoes]), ai: ai,
            wearHistory: WearHistoryMock(outfits: [recent])
        )

        await model.generate().value

        #expect(ai.recentRequests == [[recent]])
        let first = try #require(model.results.first)
        #expect(Set(first.clothingIDs) == [otherDress.id, shoes.id])
    }

    @Test func keepsARecentOutfitWhenItIsTheOnlyMatchAndHonorsTheToggle() async {
        let dress = garment(.dresses)
        let shoes = garment(.shoes)
        let recent = Set([dress.id, shoes.id])
        let ai = OutfitAIMock()
        ai.reply = { _, _ in [raw([dress.id.uuidString, shoes.id.uuidString])] }
        let model = OutfitGeneratorModel(
            clothing: ClothingMock(items: [dress, shoes]), ai: ai, wearHistory: WearHistoryMock(outfits: [recent])
        )

        await model.generate().value
        #expect(model.results.map { Set($0.clothingIDs) } == [recent])
        #expect(ai.recentRequests.last == [recent])

        model.preferences.avoidRecentlyWorn = false
        await model.generate().value
        #expect(model.results.map { Set($0.clothingIDs) } == [recent])
        #expect(ai.recentRequests.last == [])
    }

    @Test func insufficientWardrobeSkipsAI() async {
        let ai = OutfitAIMock()
        let model = OutfitGeneratorModel(clothing: ClothingMock(items: [garment(.shirts)]), ai: ai)
        await model.generate().value
        #expect(ai.calls.isEmpty)
        #expect(model.results.isEmpty)
        #expect(model.message == WardrobeAIError.insufficientWardrobe.errorDescription)
    }

    @Test(arguments: [AIAvailability.unsupported, .disabled, .downloading, .unavailable])
    func unavailableAIShowsReasonWithoutCallingGeneration(_ availability: AIAvailability) async {
        let ai = OutfitAIMock(availability: availability)
        let model = OutfitGeneratorModel(clothing: ClothingMock(items: [garment(.dresses), garment(.shoes)]), ai: ai)
        await model.generate().value
        #expect(ai.calls.isEmpty)
        #expect(model.results.isEmpty)
        #expect(model.message == availability.message)
    }

    @Test func retriesContextOverflowWithSmallerCandidateList() async {
        let dress = garment(.dresses)
        let shoes = garment(.shoes)
        let ai = OutfitAIMock()
        ai.reply = { _, index in
            if index == 1 { throw WardrobeAIError.contextExceeded }
            return [raw([dress.id.uuidString, shoes.id.uuidString])]
        }
        let items = [dress, shoes] + (0..<30).map { _ in garment(.accessories) }
        let model = OutfitGeneratorModel(clothing: ClothingMock(items: items), ai: ai)
        await model.generate().value
        #expect(ai.calls.map(\.count) == [20, 10])
        #expect(model.results.first?.clothingIDs == [dress.id, shoes.id])
    }

    @Test func usesValidatedWardrobeMatchWhenAIProposesInvalidItems() async {
        let dress = garment(.dresses)
        let shoes = garment(.shoes)
        let accessory = garment(.accessories)
        let clothing = ClothingMock(items: [dress, shoes, accessory])
        let ai = OutfitAIMock()
        ai.reply = { _, _ in [raw([dress.id.uuidString, shoes.id.uuidString, UUID().uuidString])] }
        let model = OutfitGeneratorModel(clothing: clothing, ai: ai)
        model.preferences.requiredID = accessory.id

        await model.generate().value

        #expect(model.results.map { Set($0.clothingIDs) } == [Set([dress.id, shoes.id, accessory.id])])
        #expect(model.message != nil)
    }

    @Test func generationVariesShoesEvenWhenAIRepeatsOnePair() async {
        let dresses = (0..<3).map { _ in garment(.dresses) }
        let shoes = (0..<3).map { _ in garment(.shoes) }
        let ai = OutfitAIMock()
        ai.reply = { _, _ in dresses.map { raw([$0.id.uuidString, shoes[0].id.uuidString]) } }
        let model = OutfitGeneratorModel(clothing: ClothingMock(items: dresses + shoes), ai: ai)

        await model.generate().value

        let shoeIDs = Set(shoes.map(\.id))
        #expect(model.results.count == 3)
        #expect(Set(model.results.flatMap(\.clothingIDs)).intersection(shoeIDs) == shoeIDs)

        model.preferences.requiredID = shoes[0].id
        await model.generate().value

        #expect(model.results.count == 3)
        #expect(Set(model.results.flatMap(\.clothingIDs)).intersection(shoeIDs) == [shoes[0].id])
    }

    @Test func localOutfitsReturnThreeDistinctMatchesWithRequiredPiece() {
        let shoes = candidate(.shoes)
        let coat = candidate(.coats)
        let required = candidate(.accessories)
        let tops = [candidate(.shirts), candidate(.tShirts), candidate(.sweaters)]
        let jeans = candidate(.jeans)
        let wardrobe = tops + [jeans, shoes, coat, required]
        let preferences = OutfitPreferences(weather: .cold, requiredID: required.id)

        let results = OutfitRules.localSuggestions(from: wardrobe, preferences: preferences)

        #expect(results.count == 3)
        #expect(Set(results.map { Set($0.clothingIDs) }).count == 3)
        for result in results {
            let items = wardrobe.filter { result.clothingIDs.contains($0.id) }
            #expect(items.count == result.clothingIDs.count)
            #expect(OutfitRules.valid(items, for: preferences))
        }
    }

    @Test func localOutfitsCanVaryAnOptionalAccessory() {
        let dress = candidate(.dresses)
        let shoes = candidate(.shoes)
        let accessories = [candidate(.accessories), candidate(.accessories)]
        let results = OutfitRules.localSuggestions(
            from: [dress, shoes] + accessories, preferences: OutfitPreferences()
        )

        #expect(Set(results.map { Set($0.clothingIDs) }) == [
            Set([dress.id, shoes.id]),
            Set([dress.id, shoes.id, accessories[0].id]),
            Set([dress.id, shoes.id, accessories[1].id])
        ])
    }

    @Test func rechecksIDsAfterAIResponds() async {
        let dress = garment(.dresses)
        let shoes = garment(.shoes)
        let clothing = ClothingMock(items: [dress, shoes])
        let ai = OutfitAIMock()
        ai.reply = { _, _ in
            clothing.items.removeAll { $0.id == shoes.id }
            return [raw([dress.id.uuidString, shoes.id.uuidString])]
        }
        let model = OutfitGeneratorModel(clothing: clothing, ai: ai)
        await model.generate().value
        #expect(model.results.isEmpty)
        #expect(model.message == WardrobeAIError.insufficientWardrobe.errorDescription)
    }

    @Test func cancellationDiscardsAResponseEvenIfTheServiceReturnsIt() async {
        let dress = garment(.dresses)
        let shoes = garment(.shoes)
        let ai = OutfitAIMock()
        let model = OutfitGeneratorModel(clothing: ClothingMock(items: [dress, shoes]), ai: ai)
        ai.reply = { [weak model] _, _ in
            model?.cancel()
            return [raw([dress.id.uuidString, shoes.id.uuidString])]
        }
        await model.generate().value
        #expect(ai.calls.count == 1)
        #expect(model.results.isEmpty)
        #expect(model.message == nil)
        #expect(!model.isGenerating)
    }
}

@MainActor private struct RepositoryFixture {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let container: ModelContainer
    let photo = ClothingPhoto(original: Data([1]), cutout: Data([2]))
    var images: LocalImageStorage { LocalImageStorage(directory: directory) }
    var clothing: SwiftDataClothingRepository { SwiftDataClothingRepository(context: container.mainContext, images: images) }
    var outfits: SwiftDataOutfitRepository { SwiftDataOutfitRepository(context: container.mainContext, clothing: clothing) }

    init() throws {
        let schema = Schema([ClothingItem.self, Outfit.self, OutfitWear.self, OutfitPlan.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
    }

    func insert(_ category: ClothingCategory) throws -> ClothingItem {
        var draft = ClothingDraft()
        draft.name = category.rawValue
        draft.category = category
        draft.primaryColor = "Blue"
        try clothing.save(draft, photo: photo, editing: nil)
        return try #require(clothing.allItems().first { $0.category == category })
    }

    func saveOutfit(_ pieces: [ClothingItem]) throws -> Outfit {
        try outfits.save(
            OutfitSuggestion(name: "Outfit", clothingIDs: pieces.map(\.id), explanation: "A wardrobe combination."),
            preferences: OutfitPreferences(), favorite: false
        )
    }

    func cleanup() { try? FileManager.default.removeItem(at: directory) }
}

private enum TestFailure: Error { case write }

@MainActor private struct FailingCutoutStorage: ImageStoring {
    let storage: LocalImageStorage

    func write(_ data: Data, extension fileExtension: String) throws -> String {
        if fileExtension == "png" { throw TestFailure.write }
        return try storage.write(data, extension: fileExtension)
    }

    func remove(_ path: String) { storage.remove(path) }
    func url(for path: String) -> URL { storage.url(for: path) }
}

@MainActor private final class ClothingMock: ClothingRepository {
    var items: [ClothingItem]
    init(items: [ClothingItem]) { self.items = items }
    func allItems() throws -> [ClothingItem] { items }
    func matchingPhoto(_ photo: Data, excluding itemID: UUID?) throws -> ClothingItem? { nil }
    func save(_ draft: ClothingDraft, photo: ClothingPhoto?, editing item: ClothingItem?) throws {}
    func delete(_ item: ClothingItem) throws {}
    func toggleFavorite(_ item: ClothingItem) throws {}
}

@MainActor private struct WearHistoryMock: OutfitWearReading {
    let outfits: [Set<UUID>]

    func recentOutfits(endingOn date: Date, timeZone: TimeZone) throws -> [Set<UUID>] { outfits }
}

@MainActor private final class OutfitAIMock: OutfitGenerating {
    let availability: AIAvailability
    let maximumCandidates = 20
    var calls: [[WardrobeCandidate]] = []
    var recentRequests: [[Set<UUID>]] = []
    var reply: ([WardrobeCandidate], Int) throws -> [RawOutfitSuggestion] = { _, _ in [] }

    init(availability: AIAvailability = .available) { self.availability = availability }

    func generateOutfits(
        clothingItems: [WardrobeCandidate], preferences: OutfitPreferences, recentlyWorn: [Set<UUID>]
    ) async throws -> [RawOutfitSuggestion] {
        calls.append(clothingItems)
        recentRequests.append(recentlyWorn)
        return try reply(clothingItems, calls.count)
    }
}

@MainActor private func garment(_ category: ClothingCategory) -> ClothingItem {
    ClothingItem(name: category.rawValue, category: category, primaryColor: "Blue", imagePath: "photo.jpg")
}

@MainActor private func candidate(_ category: ClothingCategory) -> WardrobeCandidate {
    WardrobeCandidate(garment(category))
}

@MainActor private func ids(_ candidates: [WardrobeCandidate]) -> [String] {
    candidates.map { $0.id.uuidString }
}

@MainActor private func raw(_ ids: [String]) -> RawOutfitSuggestion {
    RawOutfitSuggestion(name: "Everyday", clothingIDs: ids, explanation: "A coordinated outfit.")
}

@MainActor
struct OpenWeatherTests {
    @Test func readsCurrentConditionsAndUsesApparentTemperature() throws {
        let response = Data("""
            {"name":"Skopje","main":{"temp":9,"feels_like":5},
             "weather":[{"id":801,"description":"few clouds","icon":"02n"}],"dt":1700000000,"timezone":3600}
            """.utf8)
        let weather = try OpenWeatherResponse.decodeWeather(response, statusCode: 200, latitude: 42)
        #expect(weather.locality == "Skopje")
        #expect(weather.temperature.value == 9)
        #expect(weather.apparentTemperature.value == 5)
        #expect(weather.symbolName == "cloud.moon")
        #expect(weather.suggestion == .cold)
        #expect(weather.season == .autumn)
    }

    @Test func selectsSeasonUsingLocalMonthAndHemisphere() throws {
        let date = try Date("2026-02-28T23:30:00Z", strategy: .iso8601)
        #expect(Season.localSeason(on: date, latitude: 42, utcOffset: 0) == .winter)
        #expect(Season.localSeason(on: date, latitude: 42, utcOffset: 3600) == .spring)
        #expect(Season.localSeason(on: date, latitude: -34, utcOffset: 3600) == .autumn)
    }

    @Test func distinguishesInvalidKeysAndRateLimits() {
        #expect(throws: CurrentWeatherError.invalidKey) {
            try OpenWeatherResponse.decodeWeather(Data(), statusCode: 401, latitude: 42)
        }
        #expect(throws: CurrentWeatherError.quotaExceeded) {
            try OpenWeatherResponse.decodeWeather(Data(), statusCode: 429, latitude: 42)
        }
    }
}
