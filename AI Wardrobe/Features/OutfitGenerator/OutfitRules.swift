import Foundation

enum Weather: String, CaseIterable, Identifiable {
    case cold = "Cold", mild = "Mild", warm = "Warm", hot = "Hot"
    var id: Self { self }

    init(apparentCelsius: Double) {
        switch apparentCelsius {
        case ..<8: self = .cold
        case ..<17: self = .mild
        case ..<27: self = .warm
        default: self = .hot
        }
    }
}

extension Season {
    static func localSeason(on date: Date, latitude: Double, utcOffset: Int) -> Season {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: utcOffset) ?? .gmt
        let localMonth = calendar.component(.month, from: date)
        let month = latitude < 0 ? (localMonth + 5) % 12 + 1 : localMonth
        switch month {
        case 3...5: return .spring
        case 6...8: return .summer
        case 9...11: return .autumn
        default: return .winter
        }
    }
}

enum OutfitSlot: String, CaseIterable, Identifiable {
    case top, bottom, dress, outerwear, shoes, accessory

    var id: Self { self }
}

extension ClothingCategory {
    var outfitSlot: OutfitSlot? {
        switch self {
        case .tShirts, .shirts, .sweaters, .hoodies: .top
        case .jeans, .trousers, .shorts, .skirts: .bottom
        case .dresses: .dress
        case .jackets, .coats: .outerwear
        case .shoes: .shoes
        case .accessories: .accessory
        case .other: nil
        }
    }
}

struct OutfitPreferences {
    var occasion: Occasion = .casual
    var weather: Weather = .mild
    var season: Season = .spring
    var preferredColor = ""
    var requiredID: UUID?
    var avoidRecentlyWorn = true
}

struct WardrobeCandidate: Identifiable {
    let id: UUID
    let name: String
    let category: ClothingCategory
    let primaryColor: String
    let secondaryColors: [String]
    let style: ClothingStyle
    let seasons: [Season]
    let createdAt: Date

    init(_ item: ClothingItem) {
        id = item.id
        name = item.name
        category = item.category
        primaryColor = item.primaryColor
        secondaryColors = item.secondaryColors
        style = item.style
        seasons = item.seasons
        createdAt = item.createdAt
    }
}

struct OutfitSuggestion: Identifiable {
    let id = UUID()
    var name: String
    var clothingIDs: [UUID]
    var explanation: String
}

struct RawOutfitSuggestion {
    let name: String
    let clothingIDs: [String]
    let explanation: String
}

enum OutfitRules {
    static func eligible(_ item: WardrobeCandidate, for preferences: OutfitPreferences) -> Bool {
        guard let slot = item.category.outfitSlot,
              item.seasons.isEmpty || item.seasons.contains(preferences.season) else { return false }
        if preferences.weather == .hot && isWarmLayer(item) { return false }
        if preferences.occasion == .work && item.style == .sport { return false }
        let main = slot == .top || slot == .bottom || slot == .dress
        if preferences.occasion == .formal && main {
            return item.style == .formal || item.style == .smartCasual
        }
        return !(preferences.occasion == .sport && main && item.style == .formal)
    }

    static func complete(_ slots: [OutfitSlot]) -> Bool {
        let unique = Set(slots)
        return slots.count == unique.count && unique.contains(.shoes) && (unique.contains(.dress)
            ? !unique.contains(.top) && !unique.contains(.bottom)
            : unique.contains(.top) && unique.contains(.bottom))
    }

    static func valid(_ items: [WardrobeCandidate], for preferences: OutfitPreferences) -> Bool {
        let slots = items.compactMap { $0.category.outfitSlot }
        guard slots.count == items.count,
              Set(items.map(\.id)).count == items.count, complete(slots),
              items.allSatisfy({ eligible($0, for: preferences) }) else { return false }
        if let required = preferences.requiredID, !items.contains(where: { $0.id == required }) { return false }
        if preferences.weather == .cold && !items.contains(where: { isWarmLayer($0) }) { return false }
        if preferences.occasion == .sport && !items.contains(where: { isSportMain($0) }) { return false }
        return true
    }

    static func validate(
        _ suggestions: [RawOutfitSuggestion], candidates: [WardrobeCandidate], preferences: OutfitPreferences
    ) -> [OutfitSuggestion] {
        let lookup = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        var seen = Set<Set<UUID>>()
        var results: [OutfitSuggestion] = []
        for suggestion in suggestions {
            let ids = suggestion.clothingIDs.compactMap { UUID(uuidString: $0) }
            let items = ids.compactMap { lookup[$0] }
            let name = suggestion.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let explanation = suggestion.explanation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard ids.count == suggestion.clothingIDs.count, items.count == ids.count,
                  !name.isEmpty, !explanation.isEmpty, valid(items, for: preferences),
                  seen.insert(Set(ids)).inserted else { continue }
            results.append(OutfitSuggestion(name: name, clothingIDs: ids, explanation: explanation))
            if results.count == 3 { break }
        }
        return results
    }

    static func shortlist(
        _ allItems: [WardrobeCandidate], for preferences: OutfitPreferences, limit: Int,
        recentlyWorn: [Set<UUID>] = []
    ) -> [WardrobeCandidate] {
        var wearCounts: [UUID: Int] = [:]
        for outfit in recentlyWorn {
            for id in outfit { wearCounts[id, default: 0] += 1 }
        }
        let available = allItems.filter { eligible($0, for: preferences) }.sorted {
            let first = rank($0, for: preferences)
            let second = rank($1, for: preferences)
            if first != second { return first > second }
            let firstWears = wearCounts[$0.id, default: 0]
            let secondWears = wearCounts[$1.id, default: 0]
            if firstWears != secondWears { return firstWears < secondWears }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let groups = Dictionary(grouping: available) { $0.category.outfitSlot }
        guard let witness = feasibleOutfit(groups, for: preferences) else { return [] }
        var result = witness
        var included = Set(witness.map(\.id))
        var depth = 0
        while result.count < limit && depth < available.count {
            var added = false
            for slot in OutfitSlot.allCases {
                guard let group = groups[slot], depth < group.count else { continue }
                added = true
                if included.insert(group[depth].id).inserted { result.append(group[depth]) }
                if result.count == limit { break }
            }
            if !added { break }
            depth += 1
        }
        return result
    }

    static func localSuggestions(
        from candidates: [WardrobeCandidate], preferences: OutfitPreferences,
        recentlyWorn: [Set<UUID>] = []
    ) -> [OutfitSuggestion] {
        let recent = Set(recentlyWorn)
        let groups = Dictionary(grouping: candidates) { $0.category.outfitSlot }
        guard let first = feasibleOutfit(groups, for: preferences) else { return [] }

        var matches = [first]
        let firstIDs = Set(first.map(\.id))
        var seen: Set<Set<UUID>> = [firstIDs]
        var newCount = recent.contains(firstIDs) ? 0 : 1
        var remainingExclusions = first.filter { $0.id != preferences.requiredID }.map { Set([$0.id]) }
        var checkedExclusions = Set<Set<UUID>>()
        while newCount < 3, checkedExclusions.count < 96, let excluded = remainingExclusions.first {
            remainingExclusions.removeFirst()
            let remaining = groups.mapValues { group in group.filter { !excluded.contains($0.id) } }
            guard checkedExclusions.insert(excluded).inserted,
                  let pieces = feasibleOutfit(remaining, for: preferences) else { continue }
            let ids = Set(pieces.map(\.id))
            if seen.insert(ids).inserted {
                matches.append(pieces)
                if !recent.contains(ids) { newCount += 1 }
            }
            remainingExclusions.append(contentsOf: pieces.filter { $0.id != preferences.requiredID }
                .map { excluded.union([$0.id]) })
        }

        // A small wardrobe may only vary by an optional layer or accessory.
        for pieces in matches where newCount < 3 {
            for item in candidates where item.category.outfitSlot == .outerwear || item.category.outfitSlot == .accessory {
                let variant = pieces + [item]
                let ids = Set(variant.map(\.id))
                guard valid(variant, for: preferences), seen.insert(ids).inserted else { continue }
                matches.append(variant)
                if !recent.contains(ids) { newCount += 1 }
                if newCount == 3 { break }
            }
        }

        let newMatches = matches.filter { !recent.contains(Set($0.map(\.id))) }
        let previousMatches = matches.filter { recent.contains(Set($0.map(\.id))) }
        let selected = (newMatches + previousMatches).prefix(3)
        let explanation = String(localized: "Selected from your wardrobe for your chosen occasion, weather, and season.")
        return selected.enumerated().map { index, pieces in
            OutfitSuggestion(
                name: selected.count == 1
                    ? String(localized: "Wardrobe Match")
                    : String(localized: "Wardrobe Match \(index + 1)"),
                clothingIDs: pieces.map(\.id),
                explanation: explanation
            )
        }
    }

    private static func feasibleOutfit(
        _ groups: [OutfitSlot?: [WardrobeCandidate]], for preferences: OutfitPreferences
    ) -> [WardrobeCandidate]? {
        let pinned = groups.values.lazy.flatMap { $0 }.first { $0.id == preferences.requiredID }
        if preferences.requiredID != nil && pinned == nil { return nil }

        // Try a dress or separates, reserving a slot for each hard requirement.
        for base in [[OutfitSlot.top, .bottom, .shoes], [.dress, .shoes]] {
            if let slot = pinned?.category.outfitSlot, !base.contains(slot) && slot != .outerwear && slot != .accessory {
                continue
            }
            let mainSlots = base.filter { $0 != .shoes }
            let warmSlots: [OutfitSlot?] = preferences.weather == .cold ? [.top, .outerwear] : [nil]
            let sportSlots: [OutfitSlot?] = preferences.occasion == .sport ? mainSlots.map(Optional.some) : [nil]
            for warmSlot in warmSlots where warmSlot != .top || base.contains(.top) {
                for sportSlot in sportSlots {
                    var slots = base
                    if warmSlot == .outerwear || pinned?.category.outfitSlot == .outerwear { slots.append(.outerwear) }
                    if pinned?.category.outfitSlot == .accessory { slots.append(.accessory) }
                    let pieces = slots.compactMap { slot in
                        groups[slot]?.first { item in
                            (pinned?.category.outfitSlot != slot || pinned?.id == item.id) &&
                            (warmSlot != slot || isWarmLayer(item)) &&
                            (sportSlot != slot || isSportMain(item))
                        }
                    }
                    if pieces.count == slots.count && valid(pieces, for: preferences) { return pieces }
                }
            }
        }
        return nil
    }

    private static func isWarmLayer(_ item: WardrobeCandidate) -> Bool {
        [.sweaters, .hoodies, .jackets, .coats].contains(item.category)
    }

    private static func isSportMain(_ item: WardrobeCandidate) -> Bool {
        item.style == .sport && [.top, .bottom, .dress].contains(item.category.outfitSlot)
    }

    private static func rank(_ item: WardrobeCandidate, for preferences: OutfitPreferences) -> Int {
        let preferred = preferences.preferredColor.trimmingCharacters(in: .whitespacesAndNewlines)
        let colorMatch = !preferred.isEmpty && ([item.primaryColor] + item.secondaryColors)
            .contains { $0.localizedStandardContains(preferred) }
        let styles: [ClothingStyle] = switch preferences.occasion {
        case .casual: [.casual, .smartCasual]
        case .work, .dinner, .party: [.smartCasual, .formal]
        case .formal: [.formal, .smartCasual]
        case .sport: [.sport]
        }
        let weatherMatch = preferences.weather == .cold ? isWarmLayer(item) : !isWarmLayer(item)
        return (weatherMatch ? 4 : 0) + (styles.contains(item.style) ? 2 : 0) + (colorMatch ? 1 : 0)
    }
}
