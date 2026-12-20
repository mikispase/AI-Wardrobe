import SwiftData
import SwiftUI

struct WardrobeCategoriesView: View {
    let selectCategory: (ClothingCategory) -> Void
    @Query private var items: [ClothingItem]

    var body: some View {
        let counts = WardrobeViewModel.categoryCounts(in: items)
        List {
            if counts.isEmpty {
                ContentUnavailableView("No Clothing Categories", systemImage: "hanger")
            }
            ForEach(ClothingCategory.allCases) { category in
                if let count = counts[category] {
                    Button {
                        selectCategory(category)
                    } label: {
                        LabeledContent {
                            Text(count, format: .number)
                        } label: {
                            Text(category.title)
                        }
                    }
                }
            }
        }
        .navigationTitle("Categories")
    }
}
