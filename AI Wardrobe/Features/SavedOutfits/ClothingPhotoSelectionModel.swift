import Foundation
import Observation

@Observable
final class ClothingPhotoSelectionModel {
    private(set) var selectedIDs: Set<UUID>
    var errorMessage: String?
    private let onSave: (Set<UUID>) throws -> Void

    init(selectedIDs: Set<UUID> = [], onSave: @escaping (Set<UUID>) throws -> Void) {
        self.selectedIDs = selectedIDs
        self.onSave = onSave
    }

    func toggle(_ id: UUID) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) }
        else { selectedIDs.insert(id) }
    }

    func save() {
        do { try onSave(selectedIDs) }
        catch { errorMessage = error.localizedDescription }
    }

    static func matching(_ items: [ClothingItem], search: String, selectedIDs: Set<UUID>) -> [ClothingItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty ? items : items.filter {
            $0.name.localizedStandardContains(query) || $0.primaryColor.localizedStandardContains(query)
        }
        guard !selectedIDs.isEmpty else { return matches }

        let selected = matches.filter { selectedIDs.contains($0.id) }
        let remaining = matches.filter { !selectedIDs.contains($0.id) }
        return selected + remaining
    }
}
