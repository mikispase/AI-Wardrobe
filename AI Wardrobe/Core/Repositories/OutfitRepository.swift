import Foundation
import SwiftData

protocol OutfitWearReading {
    func recentOutfits(endingOn date: Date, timeZone: TimeZone) throws -> [Set<UUID>]
}

protocol OutfitRepository: OutfitWearReading {
    func save(_ suggestion: OutfitSuggestion, preferences: OutfitPreferences, favorite: Bool) throws -> Outfit
    func saveManual(_ suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws -> Outfit
    func update(_ outfit: Outfit, with suggestion: OutfitSuggestion, occasion: Occasion, favorite: Bool) throws
    func delete(_ outfit: Outfit) throws
    func toggleFavorite(_ outfit: Outfit) throws
    func recordWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws
    func recordWear(clothingIDs: Set<UUID>, on date: Date, timeZone: TimeZone) throws
    func removeWear(of outfit: Outfit, on date: Date, timeZone: TimeZone) throws
    func updateWear(_ entry: OutfitWear, on date: Date, timeZone: TimeZone, replacementID: UUID?) throws
    func deleteWear(_ entry: OutfitWear) throws
}

struct SwiftDataOutfitRepository: OutfitRepository {
    let context: ModelContext
    let clothing: any ClothingRepository

    func save(_ suggestion: OutfitSuggestion, preferences: OutfitPreferences, favorite: Bool) throws -> Outfit {
        let pieces = try resolve(suggestion.clothingIDs)
        guard OutfitRules.valid(pieces.map { WardrobeCandidate($0) }, for: preferences)
        else { throw WardrobeAIError.invalidResponse }
        return try persist(suggestion, pieces: pieces, occasion: preferences.occasion, favorite: favorite)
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
            outfitID: UUID(), name: String(localized: "Wardrobe Outfit"), items: pieces, date: date, timeZone: timeZone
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
        editing existing: Outfit? = nil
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
        case .outfitRemoved: String(localized: "This outfit has been removed.")
        case .missingName: String(localized: "Enter a name for this outfit.")
        case .incompleteOutfit: String(localized: "Choose shoes and either a dress or a top and bottom.")
        }
    }
}

enum WearEntryError: LocalizedError {
    case removed, alreadyLogged, noClothing

    var errorDescription: String? {
        switch self {
        case .noClothing: String(localized: "Select at least one clothing photo.")
        case .removed: String(localized: "This calendar entry has been removed.")
        case .alreadyLogged: String(localized: "This outfit is already logged on that date.")
        }
    }
}
