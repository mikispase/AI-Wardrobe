import Foundation
import SwiftData

protocol OutfitWearReading {
    func recentOutfits(endingOn date: Date, timeZone: TimeZone) throws -> [Set<UUID>]
}

protocol OutfitRepository: OutfitWearReading {
    func wearEntries(on date: Date, timeZone: TimeZone) throws -> [OutfitWear]
    func wearEntries(in days: ClosedRange<Int>?) throws -> [OutfitWear]
    func savedOutfits() throws -> [Outfit]
    func plannedOutfits(in days: ClosedRange<Int>?) throws -> [OutfitPlan]
    func save(
        _ suggestion: OutfitSuggestion, preferences: OutfitPreferences, favorite: Bool,
        wornOn: Date?, timeZone: TimeZone
    ) throws -> Outfit
    func saveManual(_ suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws -> Outfit
    func update(_ outfit: Outfit, with suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws
    func delete(_ outfit: Outfit) throws
    func toggleFavorite(_ outfit: Outfit) throws
    func recordWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws
    func recordWear(clothingIDs: Set<UUID>, on date: Date, timeZone: TimeZone) throws
    func removeWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws
    func updateWear(_ entry: OutfitWear, on date: Date, timeZone: TimeZone, replacementID: UUID?) throws
    func deleteWear(_ entry: OutfitWear) throws
    func planOutfit(_ outfit: Outfit, on date: Date, timeZone: TimeZone) throws
    func planOutfit(clothingIDs: Set<UUID>, on date: Date, timeZone: TimeZone) throws
    func updatePlan(_ plan: OutfitPlan, on date: Date, timeZone: TimeZone, replacementIDs: Set<UUID>?) throws
    func removePlan(_ plan: OutfitPlan) throws
    func markPlanWorn(_ plan: OutfitPlan, now: Date, timeZone: TimeZone) throws
}

extension OutfitRepository {
    func save(_ suggestion: OutfitSuggestion, preferences: OutfitPreferences, favorite: Bool) throws -> Outfit {
        try save(suggestion, preferences: preferences, favorite: favorite, wornOn: nil, timeZone: .current)
    }
}

struct SwiftDataOutfitRepository: OutfitRepository {
    let context: ModelContext
    let clothing: any ClothingRepository

    func wearEntries(on date: Date, timeZone: TimeZone) throws -> [OutfitWear] {
        let day = OutfitWear.dayKey(for: date, timeZone: timeZone)
        return try wearEntries(in: day...day)
    }

    func wearEntries(in days: ClosedRange<Int>?) throws -> [OutfitWear] {
        var request = FetchDescriptor<OutfitWear>(
            sortBy: [SortDescriptor(\.dayKey, order: .reverse),
                     SortDescriptor(\.recordedAt, order: .reverse), SortDescriptor(\.key)]
        )
        if let days {
            let first = days.lowerBound
            let last = days.upperBound
            request.predicate = #Predicate { $0.dayKey >= first && $0.dayKey <= last }
        }
        return try context.fetch(request)
    }

    func savedOutfits() throws -> [Outfit] {
        try context.fetch(FetchDescriptor<Outfit>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
    }

    func plannedOutfits(in days: ClosedRange<Int>?) throws -> [OutfitPlan] {
        var request = FetchDescriptor<OutfitPlan>(
            sortBy: [SortDescriptor(\.dayKey), SortDescriptor(\.key)]
        )
        if let days {
            let first = days.lowerBound
            let last = days.upperBound
            request.predicate = #Predicate { $0.dayKey >= first && $0.dayKey <= last }
        }
        return try context.fetch(request)
    }

    func save(
        _ suggestion: OutfitSuggestion, preferences: OutfitPreferences, favorite: Bool,
        wornOn: Date?, timeZone: TimeZone
    ) throws -> Outfit {
        let pieces = try resolve(suggestion.clothingIDs)
        guard OutfitRules.valid(pieces.map { WardrobeCandidate($0) }, for: preferences)
        else { throw WardrobeAIError.invalidResponse }
        return try persist(
            suggestion, pieces: pieces, occasion: preferences.occasion, favorite: favorite,
            wear: wornOn.map { (date: $0, timeZone: timeZone) }
        )
    }

    func saveManual(_ suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws -> Outfit {
        let pieces = try resolveManualPieces(suggestion)
        return try persist(suggestion, pieces: pieces, occasion: occasion, favorite: favorite)
    }

    func update(_ outfit: Outfit, with suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws {
        let id = outfit.id
        let request = FetchDescriptor<Outfit>(predicate: #Predicate { $0.id == id })
        guard let existing = try context.fetch(request).first else { throw ManualOutfitError.outfitRemoved }
        let pieces = try resolveManualPieces(suggestion)
        _ = try persist(suggestion, pieces: pieces, occasion: occasion, favorite: favorite, editing: existing)
    }

    func delete(_ outfit: Outfit) throws {
        let id = outfit.id
        let request = FetchDescriptor<OutfitPlan>(predicate: #Predicate { $0.outfitID == id })
        for plan in try context.fetch(request) { context.delete(plan) }
        context.delete(outfit)
        try commit()
    }

    func toggleFavorite(_ outfit: Outfit) throws {
        outfit.isFavorite.toggle()
        try commit()
    }

    func recentOutfits(endingOn date: Date, timeZone: TimeZone) throws -> [Set<UUID>] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let first = calendar.date(byAdding: .day, value: -6, to: date) else { return [] }
        let start = OutfitWear.dayKey(for: first, timeZone: timeZone)
        let end = OutfitWear.dayKey(for: date, timeZone: timeZone)
        let request = FetchDescriptor<OutfitWear>(
            predicate: #Predicate { $0.dayKey >= start && $0.dayKey <= end },
            sortBy: [SortDescriptor(\.dayKey, order: .reverse), SortDescriptor(\.recordedAt, order: .reverse)]
        )
        return try context.fetch(request).map { Set($0.clothingIDs) }
    }

    func recordWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws {
        guard try wearEntry(for: outfit.id, on: date, timeZone: timeZone) == nil else { return }
        let id = outfit.id
        let request = FetchDescriptor<Outfit>(predicate: #Predicate { $0.id == id })
        guard let existing = try context.fetch(request).first else { throw ManualOutfitError.outfitRemoved }
        context.insert(OutfitWear(outfit: existing, date: date, timeZone: timeZone))
        try commit()
    }

    func recordWear(clothingIDs: Set<UUID>, on date: Date, timeZone: TimeZone) throws {
        guard !clothingIDs.isEmpty else { throw WearEntryError.noClothing }
        let pieces = try clothing.allItems().filter { clothingIDs.contains($0.id) }
        guard pieces.count == clothingIDs.count else { throw WardrobeError.itemRemoved }
        let day = OutfitWear.dayKey(for: date, timeZone: timeZone)
        let request = FetchDescriptor<OutfitWear>(predicate: #Predicate { $0.dayKey == day })
        guard try !context.fetch(request).contains(where: { Set($0.clothingIDs) == clothingIDs }) else {
            throw WearEntryError.alreadyLogged
        }
        context.insert(OutfitWear(
            outfitID: UUID(), name: AppLanguage.current.resolve("Wardrobe Outfit"), items: pieces, date: date, timeZone: timeZone
        ))
        try commit()
    }

    func removeWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws {
        guard let entry = try wearEntry(for: outfit.id, on: date, timeZone: timeZone) else { return }
        try deleteWear(entry)
    }

    func updateWear(_ entry: OutfitWear, on date: Date, timeZone: TimeZone, replacementID: UUID?) throws {
        guard let existing = try wearEntry(key: entry.key) else { throw WearEntryError.removed }
        let outfitID = replacementID ?? existing.outfitID
        let dayKey = OutfitWear.dayKey(for: date, timeZone: timeZone)
        let updatedKey = OutfitWear.entryKey(outfitID: outfitID, dayKey: dayKey)
        if updatedKey != existing.key, try wearEntry(key: updatedKey) != nil {
            throw WearEntryError.alreadyLogged
        }

        if let replacementID, replacementID != existing.outfitID {
            let request = FetchDescriptor<Outfit>(predicate: #Predicate { $0.id == replacementID })
            guard let replacement = try context.fetch(request).first else { throw ManualOutfitError.outfitRemoved }
            existing.outfitID = replacement.id
            existing.outfitName = replacement.name
            existing.clothingIDs = replacement.clothingItems.map(\.id)
            existing.clothingNames = replacement.clothingItems.map(\.name)
        }
        existing.dayKey = dayKey
        existing.key = updatedKey
        try commit()
    }

    func deleteWear(_ entry: OutfitWear) throws {
        guard let existing = try wearEntry(key: entry.key) else { return }
        context.delete(existing)
        try commit()
    }

    func planOutfit(_ outfit: Outfit, on date: Date, timeZone: TimeZone) throws {
        let day = try plannableDay(for: date, timeZone: timeZone)
        let key = OutfitWear.entryKey(outfitID: outfit.id, dayKey: day)
        guard try outfitPlan(key: key) == nil else { return }
        let id = outfit.id
        let request = FetchDescriptor<Outfit>(predicate: #Predicate { $0.id == id })
        guard try context.fetchCount(request) > 0 else { throw ManualOutfitError.outfitRemoved }
        context.insert(OutfitPlan(outfitID: id, dayKey: day))
        try commit()
    }

    func planOutfit(clothingIDs: Set<UUID>, on date: Date, timeZone: TimeZone) throws {
        let day = try plannableDay(for: date, timeZone: timeZone)
        guard !clothingIDs.isEmpty else { throw WearEntryError.noClothing }
        let clothes = try clothing.allItems().filter { clothingIDs.contains($0.id) }
        guard clothes.count == clothingIDs.count else { throw WardrobeError.itemRemoved }
        let request = FetchDescriptor<OutfitPlan>(predicate: #Predicate { $0.dayKey == day })
        guard try !context.fetch(request).contains(where: {
            $0.clothingIDs.map { Set($0) } == clothingIDs
        }) else { return }

        context.insert(OutfitPlan(
            outfitID: UUID(), dayKey: day, clothingIDs: clothes.map(\.id), clothingNames: clothes.map(\.name)
        ))
        try commit()
    }

    func updatePlan(_ plan: OutfitPlan, on date: Date, timeZone: TimeZone, replacementIDs: Set<UUID>?) throws {
        guard let existing = try outfitPlan(key: plan.key) else { throw OutfitPlanError.removed }
        let day = try plannableDay(for: date, timeZone: timeZone)
        var outfitID = existing.outfitID
        var ids = existing.clothingIDs
        var names = existing.clothingNames

        if let replacementIDs {
            guard !replacementIDs.isEmpty else { throw WearEntryError.noClothing }
            let pieces = try clothing.allItems().filter { replacementIDs.contains($0.id) }
            guard pieces.count == replacementIDs.count else { throw WardrobeError.itemRemoved }
            if ids == nil { outfitID = UUID() }
            ids = pieces.map(\.id)
            names = pieces.map(\.name)
        }

        let key = OutfitWear.entryKey(outfitID: outfitID, dayKey: day)
        let currentKey = existing.key
        let selectedIDs = ids.map { Set($0) }
        let request = FetchDescriptor<OutfitPlan>(predicate: #Predicate { $0.dayKey == day })
        let conflicts = try context.fetch(request).contains { other in
            guard other.key != currentKey else { return false }
            return other.key == key || (selectedIDs != nil && other.clothingIDs.map { Set($0) } == selectedIDs)
        }
        guard !conflicts else { throw OutfitPlanError.alreadyPlanned }

        existing.outfitID = outfitID
        existing.dayKey = day
        existing.key = key
        existing.clothingIDs = ids
        existing.clothingNames = names
        try commit()
    }

    func removePlan(_ plan: OutfitPlan) throws {
        guard let existing = try outfitPlan(key: plan.key) else { return }
        context.delete(existing)
        try commit()
    }

    func markPlanWorn(_ plan: OutfitPlan, now: Date, timeZone: TimeZone) throws {
        guard let existing = try outfitPlan(key: plan.key) else { return }
        guard existing.dayKey <= OutfitWear.dayKey(for: now, timeZone: timeZone) else {
            throw OutfitPlanError.tooEarly
        }
        if try wearEntry(key: existing.key) == nil {
            try insertWear(for: existing, recordedAt: now)
        }
        context.delete(existing)
        try commit()
    }

    private func plannableDay(for date: Date, timeZone: TimeZone) throws -> Int {
        let day = OutfitWear.dayKey(for: date, timeZone: timeZone)
        guard day >= OutfitWear.dayKey(for: .now, timeZone: timeZone) else { throw OutfitPlanError.pastDate }
        return day
    }

    private func insertWear(for plan: OutfitPlan, recordedAt: Date) throws {
        if let ids = plan.clothingIDs, let names = plan.clothingNames {
            context.insert(OutfitWear(
                outfitID: plan.outfitID, name: AppLanguage.current.resolve("Wardrobe Outfit"), clothingIDs: ids,
                clothingNames: names, dayKey: plan.dayKey, recordedAt: recordedAt
            ))
        } else {
            let id = plan.outfitID
            let request = FetchDescriptor<Outfit>(predicate: #Predicate { $0.id == id })
            guard let outfit = try context.fetch(request).first else { throw ManualOutfitError.outfitRemoved }
            context.insert(OutfitWear(
                outfitID: outfit.id, name: outfit.name, clothingIDs: outfit.clothingItems.map(\.id),
                clothingNames: outfit.clothingItems.map(\.name), dayKey: plan.dayKey, recordedAt: recordedAt
            ))
        }
    }

    private func outfitPlan(key: String) throws -> OutfitPlan? {
        let request = FetchDescriptor<OutfitPlan>(predicate: #Predicate { $0.key == key })
        return try context.fetch(request).first
    }

    private func wearEntry(for id: UUID, on date: Date, timeZone: TimeZone) throws -> OutfitWear? {
        let dayKey = OutfitWear.dayKey(for: date, timeZone: timeZone)
        return try wearEntry(key: OutfitWear.entryKey(outfitID: id, dayKey: dayKey))
    }

    private func wearEntry(key: String) throws -> OutfitWear? {
        let request = FetchDescriptor<OutfitWear>(predicate: #Predicate { $0.key == key })
        return try context.fetch(request).first
    }

    private func resolve(_ ids: [UUID]) throws -> [ClothingItem] {
        let lookup = Dictionary(uniqueKeysWithValues: try clothing.allItems().map { ($0.id, $0) })
        let pieces = ids.compactMap { lookup[$0] }
        guard pieces.count == ids.count else { throw WardrobeError.itemRemoved }
        return pieces
    }

    private func resolveManualPieces(_ suggestion: OutfitSuggestion) throws -> [ClothingItem] {
        let pieces = try resolve(suggestion.clothingIDs)
        let slots = pieces.compactMap { $0.category.outfitSlot }
        guard slots.count == pieces.count, OutfitRules.complete(slots) else {
            throw ManualOutfitError.incompleteOutfit
        }
        return pieces
    }

    private func persist(
        _ suggestion: OutfitSuggestion, pieces: [ClothingItem], occasion: Occasion, favorite: Bool,
        editing existing: Outfit? = nil, wear: (date: Date, timeZone: TimeZone)? = nil
    ) throws -> Outfit {
        let name = suggestion.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ManualOutfitError.missingName }
        let outfit: Outfit
        if let existing {
            outfit = existing
            outfit.name = name
            outfit.clothingItems = pieces
            outfit.occasion = occasion
            outfit.outfitDescription = suggestion.explanation
            outfit.isFavorite = favorite
        } else {
            outfit = Outfit(
                name: name, clothingItems: pieces, occasion: occasion,
                outfitDescription: suggestion.explanation, isFavorite: favorite
            )
            context.insert(outfit)
        }
        if let wear {
            context.insert(OutfitWear(outfit: outfit, date: wear.date, timeZone: wear.timeZone))
        }
        try commit()
        return outfit
    }

    private func commit() throws {
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }
}

enum ManualOutfitError: LocalizedError {
    case missingName, incompleteOutfit, outfitRemoved

    var errorDescription: String? {
        switch self {
        case .outfitRemoved: AppLanguage.current.resolve("This outfit has been removed.")
        case .missingName: AppLanguage.current.resolve("Enter a name for this outfit.")
        case .incompleteOutfit: AppLanguage.current.resolve("Choose shoes and either a dress or a top and bottom.")
        }
    }
}

enum WearEntryError: LocalizedError {
    case removed, alreadyLogged, noClothing

    var errorDescription: String? {
        switch self {
        case .noClothing: AppLanguage.current.resolve("Select at least one clothing photo.")
        case .removed: AppLanguage.current.resolve("This calendar entry has been removed.")
        case .alreadyLogged: AppLanguage.current.resolve("This outfit is already logged on that date.")
        }
    }
}

enum OutfitPlanError: LocalizedError {
    case pastDate, tooEarly, removed, alreadyPlanned

    var errorDescription: String? {
        switch self {
        case .pastDate: AppLanguage.current.resolve("Choose today or a future date to plan an outfit.")
        case .removed: AppLanguage.current.resolve("This plan has been removed.")
        case .alreadyPlanned: AppLanguage.current.resolve("This outfit is already planned for that date.")
        case .tooEarly: AppLanguage.current.resolve("You can mark this outfit as worn on its planned day or later.")
        }
    }
}
