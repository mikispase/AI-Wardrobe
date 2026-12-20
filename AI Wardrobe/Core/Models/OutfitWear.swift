import Foundation
import SwiftData

@Model
final class OutfitWear {
    @Attribute(.unique) var key: String
    var outfitID: UUID
    var outfitName: String
    var clothingIDs: [UUID]
    var clothingNames: [String]
    var dayKey: Int
    var recordedAt: Date

    convenience init(outfit: Outfit, date: Date, timeZone: TimeZone) {
        self.init(outfitID: outfit.id, name: outfit.name, items: outfit.clothingItems, date: date, timeZone: timeZone)
    }

    convenience init(outfitID: UUID, name: String, items: [ClothingItem], date: Date, timeZone: TimeZone) {
        self.init(
            outfitID: outfitID, name: name, clothingIDs: items.map(\.id), clothingNames: items.map(\.name),
            dayKey: Self.dayKey(for: date, timeZone: timeZone), recordedAt: date
        )
    }

    init(outfitID: UUID, name: String, clothingIDs: [UUID], clothingNames: [String], dayKey: Int, recordedAt: Date) {
        key = Self.entryKey(outfitID: outfitID, dayKey: dayKey)
        self.outfitID = outfitID
        outfitName = name
        self.clothingIDs = clothingIDs
        self.clothingNames = clothingNames
        self.dayKey = dayKey
        self.recordedAt = recordedAt
    }

    static func entryKey(outfitID: UUID, dayKey: Int) -> String {
        "\(outfitID.uuidString)-\(dayKey)"
    }

    static func dayKey(for date: Date, timeZone: TimeZone = .current) -> Int {
        // Preserve the local date of a wear even when the device changes time zones.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }
}
