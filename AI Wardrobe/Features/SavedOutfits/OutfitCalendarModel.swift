import Foundation
import Observation

struct WearDaySelection: Identifiable {
    let date: Date
    var id: Date { date }
}

@Observable
final class OutfitCalendarModel {
    var selectedDate = Date()
    private(set) var displayedMonth = Date()
    var addingDay: WearDaySelection?
    var editingEntry: OutfitWear?
    var deletingEntry: OutfitWear?
    var errorMessage: String?

    private let repository: any OutfitRepository

    init(repository: any OutfitRepository) { self.repository = repository }

    func monthStart(in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: displayedMonth)?.start ?? displayedMonth
    }

    func weekdays(in calendar: Calendar, locale: Locale) -> [String] {
        var localizedCalendar = calendar
        localizedCalendar.locale = locale
        let labels = localizedCalendar.veryShortStandaloneWeekdaySymbols
        let first = localizedCalendar.firstWeekday - 1
        return Array(labels[first...] + labels[..<first])
    }

    func monthCells(in calendar: Calendar) -> [Date?] {
        let start = monthStart(in: calendar)
        guard let days = calendar.range(of: .day, in: .month, for: start) else { return [] }
        let weekday = calendar.component(.weekday, from: start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + days.map {
            calendar.date(byAdding: .day, value: $0 - days.lowerBound, to: start)
        }
    }

    func addOutfit(on date: Date, calendar: Calendar) {
        guard calendar.startOfDay(for: date) <= calendar.startOfDay(for: .now) else { return }
        selectedDate = date
        addingDay = WearDaySelection(date: date)
    }

    func changeMonth(by amount: Int, calendar: Calendar) {
        guard let target = calendar.date(byAdding: .month, value: amount, to: monthStart(in: calendar)) else { return }
        if calendar.isDate(target, equalTo: .now, toGranularity: .month) {
            selectToday()
        } else {
            showDate(target)
        }
    }

    func selectToday() { showDate(.now) }

    func showDate(_ date: Date) {
        selectedDate = date
        displayedMonth = date
    }

    func delete(_ entry: OutfitWear) {
        do { try repository.deleteWear(entry) }
        catch { errorMessage = error.localizedDescription }
    }
}

@Observable
final class WearEntryModel {
    var date: Date
    var replacementID: UUID?
    private(set) var errorMessage: String?
    private let repository: any OutfitRepository

    init(date: Date, repository: any OutfitRepository) {
        self.date = date
        self.repository = repository
    }

    func unloggedOutfits(_ outfits: [Outfit], history: [OutfitWear]) -> [Outfit] {
        let loggedIDs = Set(history.map(\.outfitID))
        return outfits.filter { !loggedIDs.contains($0.id) }
    }

    func update(_ entry: OutfitWear, timeZone: TimeZone) -> Bool {
        perform { try repository.updateWear(entry, on: date, timeZone: timeZone, replacementID: replacementID) }
    }

    func addOutfit(_ outfit: Outfit, timeZone: TimeZone) -> Bool {
        perform { try repository.recordWear(of: outfit, on: date, timeZone: timeZone) }
    }

    func addClothing(_ ids: Set<UUID>, timeZone: TimeZone) throws {
        try repository.recordWear(clothingIDs: ids, on: date, timeZone: timeZone)
    }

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
