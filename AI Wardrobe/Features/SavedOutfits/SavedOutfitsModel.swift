import Foundation
import Observation

@Observable
final class SavedOutfitsModel {
    var errorMessage: String?
    private var today = Date()
    private let repository: any OutfitRepository

    init(repository: any OutfitRepository) { self.repository = repository }

    func refreshToday() { today = .now }

    func wornIDs(in history: [OutfitWear]) -> Set<UUID> {
        let key = OutfitWear.dayKey(for: today)
        return Set(history.lazy.filter { $0.dayKey == key }.map(\.outfitID))
    }

    func toggleWornToday(for outfit: Outfit, history: [OutfitWear]) {
        refreshToday()
        perform {
            if wornIDs(in: history).contains(outfit.id) {
                try repository.removeWear(of: outfit, on: today, timeZone: .current)
            } else {
                try repository.recordWear(of: outfit, on: today, timeZone: .current)
            }
        }
    }

    func toggleFavorite(_ outfit: Outfit) {
        perform { try repository.toggleFavorite(outfit) }
    }

    func delete(_ outfit: Outfit) -> Bool {
        perform { try repository.delete(outfit) }
    }

    @discardableResult
    private func perform(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
