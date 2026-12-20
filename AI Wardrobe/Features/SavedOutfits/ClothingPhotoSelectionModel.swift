import Foundation
import Observation

@Observable
final class ClothingPhotoSelectionModel {
    private(set) var selectedIDs: Set<UUID> = []
    var errorMessage: String?
    private let onSave: (Set<UUID>) throws -> Void

    init(onSave: @escaping (Set<UUID>) throws -> Void) { self.onSave = onSave }

    func toggle(_ id: UUID) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) }
        else { selectedIDs.insert(id) }
    }

    func save() {
        do { try onSave(selectedIDs) }
        catch { errorMessage = error.localizedDescription }
    }

    static func matching(_ items: [ClothingItem], search: String) -> [ClothingItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.name.localizedStandardContains(query) || $0.primaryColor.localizedStandardContains(query)
        }
    }
}
