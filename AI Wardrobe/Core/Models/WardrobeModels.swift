import Foundation
import FoundationModels
import SwiftData

@Generable
enum ClothingCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case tShirts = "T-shirts", shirts = "Shirts", sweaters = "Sweaters", hoodies = "Hoodies"
    case jackets = "Jackets", coats = "Coats", jeans = "Jeans", trousers = "Trousers"
    case shorts = "Shorts", skirts = "Skirts", dresses = "Dresses", shoes = "Shoes"
    case accessories = "Accessories", other = "Other"
    var id: Self { self }
}

enum ClothingStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case casual = "Casual", smartCasual = "Smart Casual", formal = "Formal", sport = "Sport", other = "Other"
    var id: Self { self }
}

enum Season: String, Codable, CaseIterable, Identifiable, Sendable {
    case spring = "Spring", summer = "Summer", autumn = "Autumn", winter = "Winter"
    var id: Self { self }
}

enum Occasion: String, Codable, CaseIterable, Identifiable, Sendable {
    case casual = "Casual", work = "Work", dinner = "Dinner", party = "Party", formal = "Formal", sport = "Sport"
    var id: Self { self }
}

@Model
final class ClothingItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var category: ClothingCategory
    var primaryColor: String
    var secondaryColors: [String]
    var style: ClothingStyle
    var seasons: [Season]
    var itemDescription: String
    var hasEnglishAnalysis: Bool?
    var imagePath: String
    var cutoutPath: String?
    var isFavorite: Bool
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \Outfit.clothingItems)
    var outfits: [Outfit] = []

    init(name: String, category: ClothingCategory, primaryColor: String, imagePath: String) {
        id = UUID()
        self.name = name
        self.category = category
        self.primaryColor = primaryColor
        self.imagePath = imagePath
        secondaryColors = []
        style = .other
        seasons = []
        itemDescription = ""
        isFavorite = false
        createdAt = .now
    }
}

@Model
final class Outfit {
    @Attribute(.unique) var id: UUID
    var name: String
    @Relationship(deleteRule: .nullify) var clothingItems: [ClothingItem]
    var occasion: Occasion
    var outfitDescription: String
    var isFavorite: Bool
    var createdAt: Date

    init(name: String, clothingItems: [ClothingItem], occasion: Occasion, outfitDescription: String, isFavorite: Bool = false) {
        id = UUID()
        self.name = name
        self.clothingItems = clothingItems
        self.occasion = occasion
        self.outfitDescription = outfitDescription
        self.isFavorite = isFavorite
        createdAt = .now
    }
}
