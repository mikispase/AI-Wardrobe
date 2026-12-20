import SwiftData
import SwiftUI

struct HomePlannedOutfits: View {
    let outfits: [Outfit]
    let wardrobe: [ClothingItem]
    let images: any ImageStoring

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \OutfitPlan.createdAt, order: .reverse) private var plans: [OutfitPlan]
    @State private var date = Date.now

    var body: some View {
        let upcoming = HomeViewModel.upcomingPlans(plans, on: date, calendar: calendar)
        Group {
            if !upcoming.today.isEmpty || !upcoming.tomorrow.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Planned Outfits")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    HomePlanDay(title: "Today", plans: upcoming.today, outfits: outfits, wardrobe: wardrobe, images: images)
                    HomePlanDay(title: "Tomorrow", plans: upcoming.tomorrow, outfits: outfits, wardrobe: wardrobe, images: images)
                }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            date = .now
            for await _ in NotificationCenter.default.notifications(named: UIApplication.significantTimeChangeNotification) {
                date = .now
            }
        }
    }
}

private struct HomePlanDay: View {
    let title: LocalizedStringKey
    let plans: [OutfitPlan]
    let outfits: [Outfit]
    let wardrobe: [ClothingItem]
    let images: any ImageStoring

    var body: some View {
        if !plans.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(plans) { plan in
                    if let outfit = plan.preview(outfits: outfits, wardrobe: wardrobe) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(outfit.name).font(.headline)
                            if !outfit.items.isEmpty {
                                OutfitCollage(items: outfit.items, images: images)
                            }
                            if !outfit.missingNames.isEmpty {
                                Text(ListFormatter.localizedString(byJoining: outfit.missingNames))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.background, in: .rect(cornerRadius: 16))
                    }
                }
            }
        }
    }
}
