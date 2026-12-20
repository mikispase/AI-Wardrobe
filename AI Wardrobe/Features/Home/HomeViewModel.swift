import Foundation

enum HomeViewModel {
    static func categories(in items: [ClothingItem]) -> [ClothingCategory] {
        let categories = Set(items.map(\.category))
        return ClothingCategory.allCases.filter { categories.contains($0) }
    }

    static func upcomingPlans(
        _ plans: [OutfitPlan], on date: Date, calendar: Calendar
    ) -> (today: [OutfitPlan], tomorrow: [OutfitPlan]) {
        let today = OutfitWear.dayKey(for: date, timeZone: calendar.timeZone)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))
            .map { OutfitWear.dayKey(for: $0, timeZone: calendar.timeZone) }
        return (plans.filter { $0.dayKey == today }, plans.filter { $0.dayKey == tomorrow })
    }
}
