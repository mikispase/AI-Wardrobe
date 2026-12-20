import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case german = "de"
    case dutch = "nl"
    case french = "fr"
    case italian = "it"
    case macedonian = "mk"
    case albanian = "sq"
    case serbian = "sr"
    case russian = "ru"
    case spanish = "es"

    static let preferenceKey = "appLanguage"

    // Wardrobe Chat builds English replies before translating them to the conversation language.
    @TaskLocal static var override: Self?

    static var selected: Self {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .english
    }

    static var current: Self { override ?? selected }

    var id: Self { self }
    var locale: Locale { Locale(identifier: rawValue) }

    var name: String {
        switch self {
        case .english: "English"
        case .german: "Deutsch"
        case .dutch: "Nederlands"
        case .french: "Français"
        case .italian: "Italiano"
        case .macedonian: "Македонски"
        case .albanian: "Shqip"
        case .serbian: "Српски"
        case .russian: "Русский"
        case .spanish: "Español"
        }
    }

    func resolve(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}
