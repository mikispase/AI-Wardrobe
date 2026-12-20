import Foundation
import FoundationModels
import ImageIO

enum AIAvailability: Equatable {
    case available, unsupported, disabled, downloading, unavailable

    var message: String {
        switch self {
        case .available: AppLanguage.current.resolve("Apple Intelligence is ready.")
        case .unsupported: AppLanguage.current.resolve("This device does not support Apple Intelligence.")
        case .disabled: AppLanguage.current.resolve("Turn on Apple Intelligence in Settings to use AI features.")
        case .downloading: AppLanguage.current.resolve("Apple Intelligence is preparing its model. Try again later.")
        case .unavailable: AppLanguage.current.resolve("Apple Intelligence is currently unavailable.")
        }
    }
}

enum WardrobeAIError: LocalizedError {
    case unavailable(AIAvailability)
    case invalidResponse
    case garmentNotRecognized
    case generationFailed
    case insufficientWardrobe
    case contextExceeded

    var errorDescription: String? {
        switch self {
        case .unavailable(let status): status.message
        case .invalidResponse: AppLanguage.current.resolve("No outfit matched your wardrobe and preferences. Try generating again or changing your preferences.")
        case .garmentNotRecognized: AppLanguage.current.resolve("Apple Intelligence couldn’t identify a garment in this photo. You can choose another photo or enter the details yourself.")
        case .generationFailed: AppLanguage.current.resolve("Apple Intelligence could not finish this request. Try again.")
        case .insufficientWardrobe: AppLanguage.current.resolve("Your wardrobe needs more suitable pieces for these preferences. Try another season, occasion, or required item, or add clothes and shoes.")
        case .contextExceeded: AppLanguage.current.resolve("Apple Intelligence could not fit this outfit request. Try again with narrower preferences.")
        }
    }
}

protocol ClothingAnalyzing {
    var availability: AIAvailability { get }
    func analyzeClothing(image: Data) async throws -> ClothingDraft
}

@Generable
private struct ClothingAnalysis {
    @Guide(description: "True only when the photograph clearly shows a main article of clothing, footwear, or an accessory.")
    var containsGarment: Bool
    @Guide(description: "A short name based on the visible garment.")
    var name: String
    @Guide(description: "Classify the visible garment by its shape and construction. Select the closest specific category. Use Other only when the garment does not fit a listed category or the photo lacks enough detail.")
    var category: ClothingCategory
    @Guide(description: "Dominant visible color.")
    var primaryColor: String
    @Guide(description: "Additional visible colors, if any.", .maximumCount(4))
    var secondaryColors: [String]
    @Guide(description: "The closest clothing style. Choose Other when uncertain.", .anyOf(ClothingStyle.allCases.map(\.rawValue)))
    var style: String
    @Guide(description: "Suggested seasons, or an empty list if uncertain.", .maximumCount(4))
    var seasons: [String]
    @Guide(description: "One short sentence describing visible features.")
    var description: String
}

struct FoundationModelsService: ClothingAnalyzing {
    var availability: AIAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .unsupported
        case .unavailable(.appleIntelligenceNotEnabled): .disabled
        case .unavailable(.modelNotReady): .downloading
        default: .unavailable
        }
    }

    func analyzeClothing(image: Data) async throws -> ClothingDraft {
        try checkAvailability()
        guard let source = CGImageSourceCreateWithData(image as CFData, nil),
              let pixels = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PhotoProcessingError.unreadable }
        let session = LanguageModelSession {
            "You catalog a single garment from its photo. Describe visible attributes and suggest style and seasons only when reasonable. Never infer brand, fabric composition, or size."
        }
        let response: ClothingAnalysis
        do {
            response = try await session.respond(generating: ClothingAnalysis.self) {
                """
                Analyze the main article in this photo. Write the name, colors, and description in English. Keep style and season values exactly as listed.
                Classify by the garment's construction before considering its style. A collared button-up is Shirts.
                A knit pullover or knit cardigan is Sweaters. A hooded sweatshirt is Hoodies. A hooded shell is Jackets.
                Denim jeans are Jeans. Full-length chinos, leggings, and joggers are Trousers.
                Sneakers, sandals, and boots are Shoes. Bags, belts, scarves, and hats are Accessories.
                Styles: \(ClothingStyle.allCases.map(\.rawValue).joined(separator: ", ")).
                Seasons: \(Season.allCases.map(\.rawValue).joined(separator: ", ")).
                """
                Attachment(pixels)
            }.content
        } catch {
            try Task.checkCancellation()
            try checkAvailability()
            throw WardrobeAIError.generationFailed
        }
        try Task.checkCancellation()
        let name = response.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let color = response.primaryColor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard response.containsGarment else { throw WardrobeAIError.garmentNotRecognized }
        var draft = ClothingDraft()
        draft.category = response.category
        draft.name = name
        draft.primaryColor = color
        draft.secondaryColors = response.secondaryColors.joined(separator: ", ")
        draft.description = response.description
        draft.hasEnglishAnalysis = true
        draft.style = ClothingStyle(rawValue: response.style) ?? .other
        draft.seasons = Set(Season.allCases.filter { season in
            response.seasons.contains { season.rawValue.caseInsensitiveCompare($0) == .orderedSame }
        })
        return draft
    }

    func checkAvailability() throws {
        let status = availability
        guard status == .available else { throw WardrobeAIError.unavailable(status) }
    }
}
