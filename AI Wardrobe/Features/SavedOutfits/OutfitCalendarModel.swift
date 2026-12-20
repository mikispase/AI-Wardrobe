import Foundation
import Observation

struct WearDaySelection: Identifiable {
    let date: Date
    let isPlanning: Bool
    var id: Date { date }
}

@Observable
final class OutfitCalendarModel {
    var selectedDate = Date()
    private(set) var displayedMonth = Date()
    var addingDay: WearDaySelection?
    var editingPlan: OutfitPlan?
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

    func addOutfit(on date: Date, isPlanning: Bool) {
        selectedDate = date
        addingDay = WearDaySelection(date: date, isPlanning: isPlanning)
    }

    func isFuture(_ date: Date, calendar: Calendar) -> Bool {
        calendar.compare(date, to: .now, toGranularity: .day) == .orderedDescending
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

    func markWorn(_ plan: OutfitPlan, timeZone: TimeZone) {
        do { try repository.markPlanWorn(plan, now: .now, timeZone: timeZone) }
        catch { errorMessage = error.localizedDescription }
    }

    func delete(_ plan: OutfitPlan) {
        do { try repository.removePlan(plan) }
        catch { errorMessage = error.localizedDescription }
    }

    func delete(_ entry: OutfitWear) {
        do { try repository.deleteWear(entry) }
        catch { errorMessage = error.localizedDescription }
    }
}

@Observable
final class WearEntryModel {
    var date: Date
    let isPlanning: Bool
    var replacementID: UUID?
    private(set) var errorMessage: String?
    private let repository: any OutfitRepository

    init(date: Date, repository: any OutfitRepository, isPlanning: Bool = false) {
        self.date = date
        self.isPlanning = isPlanning
        self.repository = repository
    }

    func selectableOutfits(_ outfits: [Outfit], history: [OutfitWear], plans: [OutfitPlan]) -> [Outfit] {
        let excluded = Set(isPlanning ? plans.map(\.outfitID) : history.map(\.outfitID))
        return outfits.filter { !excluded.contains($0.id) }
    }

    func update(_ entry: OutfitWear, timeZone: TimeZone) -> Bool {
        perform { try repository.updateWear(entry, on: date, timeZone: timeZone, replacementID: replacementID) }
    }

    func addOutfit(_ outfit: Outfit, timeZone: TimeZone) -> Bool {
        perform {
            if isPlanning { try repository.planOutfit(outfit, on: date, timeZone: timeZone) }
            else { try repository.recordWear(of: outfit, on: date, timeZone: timeZone) }
        }
    }

    func addClothing(_ ids: Set<UUID>, timeZone: TimeZone) throws {
        if isPlanning { try repository.planOutfit(clothingIDs: ids, on: date, timeZone: timeZone) }
        else { try repository.recordWear(clothingIDs: ids, on: date, timeZone: timeZone) }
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


@Observable
final class OutfitPlanEditorModel {
    var date: Date
    var choosingClothes = false
    private(set) var selectedIDs: Set<UUID>
    private(set) var errorMessage: String?
    let earliestDate: Date

    private let originalIDs: Set<UUID>
    private let plan: OutfitPlan
    private let repository: any OutfitRepository

    init(
        plan: OutfitPlan, date: Date, calendar: Calendar, items: [ClothingItem], repository: any OutfitRepository
    ) {
        let today = calendar.startOfDay(for: .now)
        let ids = Set(items.map(\.id))
        self.earliestDate = today
        self.date = max(date, today)
        self.originalIDs = ids
        self.selectedIDs = ids
        self.plan = plan
        self.repository = repository
    }

    func selectedClothes(in wardrobe: [ClothingItem]) -> [ClothingItem] {
        wardrobe.filter { selectedIDs.contains($0.id) }
    }

    func choose(_ ids: Set<UUID>) {
        selectedIDs = ids
        choosingClothes = false
    }

    func save(timeZone: TimeZone) -> Bool {
        do {
            let replacementIDs = selectedIDs == originalIDs ? nil : selectedIDs
            try repository.updatePlan(plan, on: date, timeZone: timeZone, replacementIDs: replacementIDs)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
