import Foundation

protocol OutfitGenerating {
    var availability: AIAvailability { get }
    var maximumCandidates: Int { get }
    func generateOutfits(
        clothingItems: [WardrobeCandidate], preferences: OutfitPreferences, recentlyWorn: [Set<UUID>]
    ) async throws -> [RawOutfitSuggestion]
}

@Observable
final class OutfitGeneratorModel {
    var preferences = OutfitPreferences()
    private(set) var generationPreferences = OutfitPreferences()
    private(set) var results: [OutfitSuggestion] = []
    private(set) var isGenerating = false
    var message: String?

    private let clothing: any ClothingRepository
    private let ai: any OutfitGenerating
    private let wearHistory: (any OutfitWearReading)?
    private var task: Task<Void, Never>?

    var availability: AIAvailability { ai.availability }

    init(clothing: any ClothingRepository, ai: any OutfitGenerating, wearHistory: (any OutfitWearReading)? = nil) {
        self.clothing = clothing
        self.ai = ai
        self.wearHistory = wearHistory
    }

    @discardableResult
    func generate(using override: OutfitPreferences? = nil) -> Task<Void, Never> {
        cancel()
        results = []
        message = nil
        isGenerating = true
        generationPreferences = override ?? preferences
        let request = generationPreferences
        let generation = Task { [weak self] in
            guard let self else { return }
            await generateResults(for: request)
        }
        task = generation
        return generation
    }

    private func generateResults(for request: OutfitPreferences) async {
        defer { if !Task.isCancelled { isGenerating = false } }
        do {
            let wardrobe = try clothing.allItems().map { WardrobeCandidate($0) }
            let recent = request.avoidRecentlyWorn
                ? (try? wearHistory?.recentOutfits(endingOn: .now, timeZone: .current)) ?? []
                : []
            let limit = ai.maximumCandidates
            var candidates = OutfitRules.shortlist(wardrobe, for: request, limit: limit, recentlyWorn: recent)
            guard !candidates.isEmpty else { throw WardrobeAIError.insufficientWardrobe }
            guard ai.availability == .available else { throw WardrobeAIError.unavailable(ai.availability) }
            let raw: [RawOutfitSuggestion]
            do {
                raw = try await ai.generateOutfits(clothingItems: candidates, preferences: request, recentlyWorn: recent)
            } catch WardrobeAIError.contextExceeded {
                try Task.checkCancellation()
                candidates = OutfitRules.shortlist(wardrobe, for: request, limit: max(6, limit / 2), recentlyWorn: recent)
                raw = try await ai.generateOutfits(clothingItems: candidates, preferences: request, recentlyWorn: recent)
            }
            try Task.checkCancellation()
            let wardrobeNow = Dictionary(uniqueKeysWithValues: try clothing.allItems().map { ($0.id, WardrobeCandidate($0)) })
            let current = candidates.compactMap { wardrobeNow[$0.id] }
            let accepted = OutfitRules.validate(raw, candidates: current, preferences: request)
            if accepted.isEmpty {
                results = OutfitRules.localSuggestions(from: current, preferences: request, recentlyWorn: recent)
                guard !results.isEmpty else { throw WardrobeAIError.insufficientWardrobe }
                message = AppLanguage.current.resolve("Apple Intelligence couldn’t complete a match. These ideas come from your wardrobe.")
            } else {
                results = prioritize(accepted, from: current, preferences: request, recentlyWorn: recent)
            }
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }

    private func prioritize(
        _ accepted: [OutfitSuggestion], from candidates: [WardrobeCandidate],
        preferences: OutfitPreferences, recentlyWorn: [Set<UUID>]
    ) -> [OutfitSuggestion] {
        let recent = Set(recentlyWorn)
        let repeats = accepted.filter { recent.contains(Set($0.clothingIDs)) }
        let newIdeas = accepted.filter { !recent.contains(Set($0.clothingIDs)) }
        let shoes = Set(candidates.filter { $0.category.outfitSlot == .shoes }.map(\.id))
        func shoeID(_ suggestion: OutfitSuggestion) -> UUID? {
            suggestion.clothingIDs.first(where: shoes.contains)
        }
        let usedShoes = Set(newIdeas.compactMap(shoeID))
        if newIdeas.count == 3, usedShoes.count == min(3, shoes.count) { return accepted }
        let alreadyShown = Set(accepted.map { Set($0.clothingIDs) })
        let moreIdeas = OutfitRules.localSuggestions(from: candidates, preferences: preferences, recentlyWorn: recentlyWorn)
            .filter {
                let ids = Set($0.clothingIDs)
                return !recent.contains(ids) && !alreadyShown.contains(ids)
            }
        let variedIdeas = OutfitRules.preferDifferentShoes(newIdeas + moreIdeas, shoeID: shoeID)
        return Array((variedIdeas + repeats).prefix(3))
    }

    func applyWeather(_ weather: CurrentOutfitWeather) {
        preferences.weather = weather.suggestion
        preferences.season = weather.season
    }

    func regenerate() {
        generate(using: generationPreferences)
    }

    func cancel() {
        task?.cancel()
        task = nil
        isGenerating = false
    }
}
