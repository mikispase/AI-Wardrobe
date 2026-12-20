import Foundation

extension ClothingCategory {
    var title: LocalizedStringResource {
        switch self {
        case .tShirts: "T-shirts"
        case .shirts: "Shirts"
        case .sweaters: "Sweaters"
        case .hoodies: "Hoodies"
        case .jackets: "Jackets"
        case .coats: "Coats"
        case .jeans: "Jeans"
        case .trousers: "Trousers"
        case .shorts: "Shorts"
        case .skirts: "Skirts"
        case .dresses: "Dresses"
        case .shoes: "Shoes"
        case .accessories: "Accessories"
        case .other: "Other"
        }
    }
}

extension ClothingStyle {
    var title: LocalizedStringResource {
        switch self {
        case .casual: "Casual"
        case .smartCasual: "Smart Casual"
        case .formal: "Formal"
        case .sport: "Sport"
        case .other: "Other"
        }
    }
}

extension Season {
    var title: LocalizedStringResource {
        switch self {
        case .spring: "Spring"
        case .summer: "Summer"
        case .autumn: "Autumn"
        case .winter: "Winter"
        }
    }
}

extension Occasion {
    var title: LocalizedStringResource {
        switch self {
        case .casual: "Casual"
        case .work: "Work"
        case .dinner: "Dinner"
        case .party: "Party"
        case .formal: "Formal"
        case .sport: "Sport"
        }
    }
}

extension Weather {
    var title: LocalizedStringResource {
        switch self {
        case .cold: "Cold"
        case .mild: "Mild"
        case .warm: "Warm"
        case .hot: "Hot"
        }
    }
}
