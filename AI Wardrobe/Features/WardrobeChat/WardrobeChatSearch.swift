import Foundation
import FoundationModels

@Generable
enum WardrobeSearchSource: String, Codable {
    case clothing, savedOutfits, wearHistory, plans
}

@Generable
enum WardrobeSearchWearFilter: String, Codable {
    case worn, neverLogged, mostWorn
}

@Generable
struct WardrobeSearchIntent {
    @Guide(description: "True only for a follow-up that modifies the previous search.")
    var refine: Bool
    var source: WardrobeSearchSource?
    var countOnly: Bool?
    @Guide(description: "Category, when requested.", .anyOf([""] + ClothingCategory.allCases.map(\.rawValue)))
    var category: String?
    @Guide(description: "English clothing color. Keep qualifiers like dark blue when requested.")
    var color: String?
    @Guide(description: "Style, when requested.", .anyOf([""] + ClothingStyle.allCases.map(\.rawValue)))
    var style: String?
    @Guide(description: "Season, when requested.", .anyOf([""] + Season.allCases.map(\.rawValue)))
    var season: String?
    @Guide(description: "Outfit occasion, when requested.", .anyOf([""] + Occasion.allCases.map(\.rawValue)))
    var occasion: String?
    @Guide(description: "The name, garment subtype, or description keywords left after extracting filters.")
    var keyword: String?
    var favoritesOnly: Bool?
    var wearFilter: WardrobeSearchWearFilter?
    @Guide(description: "One date or period, e.g. yesterday, last week, last month, or 2026-12-20. For a range use its first date here.")
    var start: String?
    @Guide(description: "Last date of an explicit inclusive range. Omit for a single day or named period.")
    var end: String?
    @Guide(description: "A single date for forecast-based clothing search. Use today if none is stated.")
    var forecastDate: String?
}

struct WardrobeSearchQuery: Codable {
    enum DateField: String, Codable {
        case record, forecast
    }

    var source: WardrobeSearchSource
    var countOnly = false
    var category: ClothingCategory?
    var color: String?
    var style: ClothingStyle?
    var season: Season?
    var occasion: Occasion?
    var keyword: String?
    var favoritesOnly = false
    var wearFilter: WardrobeSearchWearFilter?
    var days: ClosedRange<Int>?
    var forecastDay: Int?
    var waitingForDate: DateField?

    var filtersGarments: Bool {
        category != nil || color != nil || style != nil || season != nil
    }

    init(source: WardrobeSearchSource = .clothing) {
        self.source = source
    }

    static func quickSearch(
        _ message: String, previous: Self?, now: Date, calendar: Calendar
    ) -> Self? {
        if let query = standaloneSearch(message) { return query }
        let text = message.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.wholeMatch(
            of: /(?:what do i have planned(?: for)?|what(?: is|'s|’s) planned(?: for)?|show(?: me)? (?:my )?plans(?: for)?) (.+?)[.!?]?/
        ), let days = try? WardrobeSearchDates.range(start: String(match.1), end: nil, now: now, calendar: calendar) {
            var query = Self(source: .plans)
            query.days = days
            return query
        }
        if let match = text.wholeMatch(of: /what did i add (.+?)[.!?]?/),
           let days = try? WardrobeSearchDates.range(start: String(match.1), end: nil, now: now, calendar: calendar) {
            var query = Self()
            query.days = days
            return query
        }
        if var previous {
            if text.wholeMatch(of: /how many(?: of (?:those|them))?(?: are there)?[?]?/) != nil {
                previous.countOnly = true
                return previous
            }
            if text.wholeMatch(of: /show(?: me)? (?:them|those|the results)[.!]?/) != nil {
                previous.countOnly = false
                return previous
            }
            if previous.source == .clothing,
               let match = text.wholeMatch(of: /(?:show(?: me)? )?(?:only|just) ([a-z -]+?)[.!?]?/),
               let category = category(named: String(match.1)) {
                previous.category = category
                previous.countOnly = false
                return previous
            }
        }
        let count = text.wholeMatch(of: /how many (?:pieces of )?([a-z -]+?) do i (?:have|own)[?]?/)
        let show = text.wholeMatch(of: /show(?: me)? (?:my |all )?([a-z -]+?)[.!?]?/)
        guard let term = count.map({ String($0.1) }) ?? show.map({ String($0.1) }) else { return nil }

        var query = Self()
        query.countOnly = count != nil
        let colors = ["dark blue", "light blue", "navy blue", "grey"] + colorAliases.keys.sorted()
        let garment: String
        if let color = colors.first(where: { term.hasPrefix($0 + " ") }) {
            query.color = color
            garment = String(term.dropFirst(color.count + 1))
        } else if let separator = term.firstIndex(of: " "),
                  case let color = normalizedColor(String(term[..<separator]), toleratesTypos: true),
                  colorAliases[color] != nil {
            query.color = color
            garment = String(term[term.index(after: separator)...])
        } else {
            garment = term
        }
        if let category = category(named: garment, toleratesTypos: count != nil || show != nil) {
            query.category = category
        } else if !["clothing items", "clothing", "clothes", "items", "pieces", "garments"].contains(garment) {
            return nil
        }
        return query
    }

    static func standaloneSearch(_ message: String) -> Self? {
        let text = message.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let corrected = correctedMacedonianCount(text)
        if corrected.wholeMatch(
            of: /(?:(?:v?kupno|в?купно) )?(?:kolku|колку) (?:(?:v?kupno|в?купно) )?(?:(?:parcinja |парчиња )?(?:oblek[ai]|облек[аи])|parcinja|парчиња) (?:imam|имам)(?: (?:v?kupno|в?купно))?/
        ) != nil {
            var query = Self()
            query.countOnly = true
            return query
        }
        let count = corrected.wholeMatch(of: /(?:kolku|колку) (?:parcinja |парчиња )?(.+?) (?:obleka|облека|parcinja|парчиња) (?:imam|имам)/)
        let show = text.wholeMatch(of: /(?:show(?: me)?|find|prebaraj|пребарај|pokazi(?: mi)?|покажи(?: ми)?) (.+)/)
        let colorTerm = String(count?.1 ?? show?.1 ?? text[...])
        let color = normalizedColor(colorTerm, toleratesTypos: count != nil || show != nil || colorTerm.contains(" "))
        guard colorAliases[color] != nil || ["dark blue", "light blue", "navy blue"].contains(color) else {
            return nil
        }
        var query = Self()
        query.color = color
        query.countOnly = count != nil
        return query
    }

    static func correctedMacedonianCount(_ text: String) -> String {
        let groups = [
            ["vkupno", "вкупно"],
            ["kolku", "колку"],
            ["parcinja", "парчиња"],
            ["obleka", "obleki", "облека", "облеки"],
            ["imam", "имам"]
        ]
        let ranges = text.ranges(of: /\p{L}+/)
        let words = ranges.map { text[$0].lowercased() }
        guard words.count >= 3, words.contains(where: { word in
            groups[1].contains { $0 == word || oneEditApart($0, word) }
        }) else { return text }
        var corrected = text
        for (range, word) in zip(ranges, words).reversed() {
            guard !groups.contains(where: { $0.contains(word) }) else { continue }
            let matches = groups.flatMap { $0 }.filter { oneEditApart($0, word) }
            guard matches.count == 1, let replacement = matches.first else { continue }
            let capitalized = text[range].first?.isUppercase == true
            corrected.replaceSubrange(range, with: capitalized ? replacement.capitalized : replacement)
        }
        return corrected
    }

    private static func oneEditApart(_ first: String, _ second: String) -> Bool {
        let a = Array(first)
        let b = Array(second)
        guard min(a.count, b.count) >= 3, abs(a.count - b.count) <= 1 else { return false }
        if a.count == b.count {
            let differences = a.indices.filter { a[$0] != b[$0] }
            if differences.count == 1 { return true }
            guard differences.count == 2 else { return false }
            let (left, right) = (differences[0], differences[1])
            return right == left + 1 && a[left] == b[right] && a[right] == b[left]
        }
        let (short, long) = a.count < b.count ? (a, b) : (b, a)
        let mismatch = short.indices.first { short[$0] != long[$0] } ?? short.count
        return short.dropFirst(mismatch).elementsEqual(long.dropFirst(mismatch + 1))
    }

    private static func category(named name: String, toleratesTypos: Bool = false) -> ClothingCategory? {
        if let exact = ClothingCategory.allCases.first(where: { category in
            let label = category.rawValue.lowercased()
            return label == name || label == name + "s" || label == name + "es"
        }) {
            return exact
        }
        guard toleratesTypos, name.count >= 4 else { return nil }
        let matches = ClothingCategory.allCases.filter { oneEditApart($0.rawValue.lowercased(), name) }
        return matches.count == 1 ? matches.first : nil
    }

    init(_ intent: WardrobeSearchIntent, previous: Self?, now: Date, calendar: Calendar) throws {
        if intent.refine, let previous {
            self = previous
            if let source = intent.source, source != self.source {
                self = Self(source: source)
            }
        } else {
            self = Self(source: intent.source ?? .clothing)
        }

        countOnly = intent.countOnly ?? countOnly
        category = try Self.value(intent.category, as: ClothingCategory.self) ?? category
        color = Self.nonempty(intent.color) ?? color
        style = try Self.value(intent.style, as: ClothingStyle.self) ?? style
        season = try Self.value(intent.season, as: Season.self) ?? season
        occasion = try Self.value(intent.occasion, as: Occasion.self) ?? occasion
        keyword = Self.nonempty(intent.keyword) ?? keyword
        favoritesOnly = intent.favoritesOnly ?? favoritesOnly
        wearFilter = intent.wearFilter ?? wearFilter

        var start = Self.nonempty(intent.start)
        var forecast = Self.nonempty(intent.forecastDate)
        if waitingForDate == .forecast, forecast == nil {
            forecast = start
            start = nil
        }
        if let start {
            do {
                days = try WardrobeSearchDates.range(
                    start: start, end: Self.nonempty(intent.end), now: now, calendar: calendar
                )
                waitingForDate = nil
            } catch {
                waitingForDate = .record
                return
            }
        } else if Self.nonempty(intent.end) != nil {
            waitingForDate = .record
            return
        }
        if let forecast {
            guard let date = WardrobeChatDates.resolve(forecast, now: now, calendar: calendar) else {
                waitingForDate = .forecast
                return
            }
            waitingForDate = nil
            forecastDay = OutfitWear.dayKey(for: date, timeZone: calendar.timeZone)
        }
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private static func value<T: RawRepresentable & CaseIterable>(_ value: String?, as type: T.Type) throws -> T?
        where T.RawValue == String {
        guard let value = nonempty(value) else { return nil }
        guard let result = T.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(value) == .orderedSame }) else {
            throw WardrobeSearchError.filter
        }
        return result
    }

    func matches(_ item: ClothingItem, includeKeyword: Bool = true, includeFavorite: Bool = true) -> Bool {
        (category == nil || item.category == category)
            && (style == nil || item.style == style)
            && (season.map(item.seasons.contains) ?? true)
            && (!includeFavorite || !favoritesOnly || item.isFavorite)
            && (color.map { matchesColor($0, item: item) } ?? true)
            && (!includeKeyword || keyword.map { term in
                [item.name, item.itemDescription, item.category.rawValue, AppLanguage.macedonian.resolve(item.category.title)]
                    .contains { Self.matchesText(term, in: $0) }
                    || (["sneaker", "sneakers", "trainers"].contains(term.lowercased())
                        && item.category == .shoes && (item.style == .sport
                            || [item.name, item.itemDescription].contains { $0.localizedStandardContains("патики") }))
            } ?? true)
    }

    func matchesKeyword(_ values: [String]) -> Bool {
        keyword.map { term in values.contains { Self.matchesText(term, in: $0) } } ?? true
    }

    private static func matchesText(_ term: String, in value: String) -> Bool {
        if value.localizedStandardContains(term) { return true }
        let word = term.lowercased()
        guard word.count >= 5, word.allSatisfy(\.isLetter) else { return false }
        return value.lowercased().split { !$0.isLetter }.contains { oneEditApart(word, String($0)) }
    }

    private func matchesColor(_ color: String, item: ClothingItem) -> Bool {
        let requested = Self.normalizedColor(color, toleratesTypos: true)
        let stored = Self.normalizedColor(item.primaryColor)
        return stored == requested || stored.split(separator: " ").contains(Substring(requested))
    }

    private static let colorAliases: [String: Set<String>] = [
            "black": ["црн", "црна", "црно", "црни", "crn", "crna", "crno", "crni"],
            "white": ["бел", "бела", "бело", "бели", "bel", "bela", "belo", "beli"],
            "blue": ["син", "сина", "сино", "сини", "sin", "sina", "sino", "sini"],
            "red": ["црвен", "црвена", "црвено", "црвени", "crven", "crvena"],
            "green": ["зелен", "зелена", "зелено", "зелени", "zelen", "zelena"],
            "gray": ["grey", "сив", "сива", "сиво", "сиви", "siv", "siva"],
            "brown": ["кафеав", "кафеава", "кафеаво", "кафеави", "kafeav", "kafeava"],
            "yellow": ["жолт", "жолта", "жолто", "жолти", "zolt", "zolta"],
            "pink": ["розов", "розова", "розово", "розови", "rozov", "rozova"],
            "purple": ["виолетов", "виолетова", "виолетово", "виолетови"],
            "orange": ["портокалов", "портокалова", "портокалово", "портокалови"],
            "beige": ["беж", "бежова", "bež"],
            "navy": ["тегет", "teget"],
            "gold": ["златна", "zlatna"],
            "silver": ["сребрена", "srebrena"]
    ]

    private static func normalizedColor(_ value: String, toleratesTypos: Bool = false) -> String {
        let labels: Set<String> = ["color", "colour", "боја", "boja"]
        return value.lowercased().split { !$0.isLetter }.map(String.init).filter {
            !labels.contains($0)
        }.map { word in
            if let exact = colorAliases.first(where: { $0.key == word || $0.value.contains(word) }) {
                return exact.key
            }
            guard toleratesTypos else { return word }
            let matches = colorAliases.filter { color, aliases in
                oneEditApart(color, word) || aliases.contains { oneEditApart($0, word) }
            }
            return matches.count == 1 ? matches.first?.key ?? word : word
        }.joined(separator: " ")
    }

    static func wearDays(_ entries: [OutfitWear]) -> [UUID: Set<Int>] {
        var result: [UUID: Set<Int>] = [:]
        for entry in entries {
            for id in entry.clothingIDs {
                result[id, default: []].insert(entry.dayKey)
            }
        }
        return result
    }
}

enum WardrobeSearchError: LocalizedError {
    case date, filter

    var errorDescription: String? {
        switch self {
        case .date:
            AppLanguage.current.resolve("Which date or period do you mean? Try yesterday, last week, or an exact date.")
        case .filter:
            AppLanguage.current.resolve("I couldn’t identify one of the filters. Try a category, color, style, or season.")
        }
    }
}

enum WardrobeSearchDates {
    static func range(start: String, end: String?, now: Date, calendar: Calendar) throws -> ClosedRange<Int> {
        let today = calendar.startOfDay(for: now)
        var periodCalendar = calendar
        periodCalendar.firstWeekday = 2
        let interval: DateInterval?
        switch start.lowercased() {
        case "this week": interval = periodCalendar.dateInterval(of: .weekOfYear, for: today)
        case "last week": interval = periodCalendar.date(byAdding: .day, value: -7, to: today)
            .flatMap { periodCalendar.dateInterval(of: .weekOfYear, for: $0) }
        case "this month": interval = calendar.dateInterval(of: .month, for: today)
        case "last month": interval = calendar.date(byAdding: .month, value: -1, to: today)
            .flatMap { calendar.dateInterval(of: .month, for: $0) }
        default: interval = nil
        }

        let first: Date
        let last: Date
        if let interval, end == nil,
           let finalDay = calendar.date(byAdding: .day, value: -1, to: interval.end) {
            first = interval.start
            last = finalDay
        } else if start.lowercased() == "last 7 days", end == nil,
                  let firstDay = calendar.date(byAdding: .day, value: -6, to: today) {
            first = firstDay
            last = today
        } else if let resolved = WardrobeChatDates.resolve(start, now: now, calendar: calendar) {
            first = resolved
            if let end {
                guard let finalDay = WardrobeChatDates.resolve(end, now: now, calendar: calendar) else {
                    throw WardrobeSearchError.date
                }
                last = finalDay
            } else {
                last = first
            }
        } else {
            throw WardrobeSearchError.date
        }

        let lower = OutfitWear.dayKey(for: first, timeZone: calendar.timeZone)
        let upper = OutfitWear.dayKey(for: last, timeZone: calendar.timeZone)
        guard lower <= upper else { throw WardrobeSearchError.date }
        return lower...upper
    }
}

struct WardrobeSearchResults: Codable {
    var pieces: [WardrobeChatPiece] = []
    var outfits: [WardrobeChatCard] = []
    let countOnly: Bool

    var count: Int { pieces.count + outfits.count }
}
