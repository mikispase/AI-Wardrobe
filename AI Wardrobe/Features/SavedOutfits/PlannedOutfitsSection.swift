import SwiftUI

struct PlannedOutfitsSection: View {
    let plans: [OutfitPlan]
    let outfits: [Outfit]
    let wardrobe: [ClothingItem]
    let images: any ImageStoring
    let model: OutfitCalendarModel
    let isFuture: Bool

    @Environment(\.calendar) private var calendar

    var body: some View {
        Text("Planned")
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
        ForEach(plans) { plan in
            if let outfit = plan.preview(outfits: outfits, wardrobe: wardrobe) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(outfit.name).font(.headline)
                        Spacer()
                        Menu {
                            Button("Edit Plan", systemImage: "pencil") {
                                model.editingPlan = plan
                            }
                            Button("Remove Plan", systemImage: "trash", role: .destructive) {
                                model.delete(plan)
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(.rect)
                        }
                        .accessibilityLabel("Options for \(outfit.name)")
                    }
                    OutfitCollage(items: outfit.items, images: images)
                    if !outfit.missingNames.isEmpty {
                        Text(ListFormatter.localizedString(byJoining: outfit.missingNames))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !isFuture {
                        Button("Mark as Worn", systemImage: "checkmark") {
                            model.markWorn(plan, timeZone: calendar.timeZone)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.background, in: .rect(cornerRadius: 18))
            }
        }
    }
}
