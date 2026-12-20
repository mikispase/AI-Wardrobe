import Foundation
import MLKitTranslate
import NaturalLanguage

enum WardrobeChatTranslation: LocalizedError {
    case unavailable
    case downloadTimedOut

    var errorDescription: String? {
        switch self {
        case .unavailable:
            AppLanguage.current.resolve("Translation is unavailable. Connect to Wi-Fi or try sending the message in English.")
        case .downloadTimedOut:
            AppLanguage.current.resolve("The translation model is taking too long to download. Check your Wi-Fi connection and try again.")
        }
    }

    static func supports(_ code: String) -> Bool {
        TranslateLanguage.allLanguages().contains(TranslateLanguage(rawValue: code))
    }

    static func language(for text: String, previous: String?, appLanguage: AppLanguage = .selected) -> String {
        let fallback = previous.flatMap { supports($0) ? $0 : nil }
            ?? (supports(appLanguage.rawValue) ? appLanguage.rawValue : "en")
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        let macedonianMarkers: Set<String> = [
            "utre", "vcera", "vchera", "nosev", "nosam", "oblecam", "vremeto", "sakam", "predlozi",
            "kombinacija", "pantaloni", "patiki", "kolku", "obleka", "objeka", "parcinja",
            "што", "утре", "носев", "носам", "облечам", "сакам", "колку", "облека", "парчиња", "boja", "боја"
        ]
        if !macedonianMarkers.isDisjoint(with: words) { return "mk" }
        if words.isEmpty { return fallback }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let guesses = recognizer.languageHypotheses(withMaximum: 2).sorted { $0.value > $1.value }
        if let best = guesses.first, best.value >= 0.55,
           guesses.count == 1 || best.value - guesses[1].value >= 0.15,
           supports(best.key.rawValue) {
            return best.key.rawValue
        }
        let englishDetails: Set<String> = ["today", "yesterday", "tomorrow", "tommorow", "disco", "disko", "clubbing",
                                           "casual", "work", "dinner", "party", "formal", "sport", "dressier", "jeans"]
        if !englishDetails.isDisjoint(with: words) { return "en" }
        return fallback
    }

    static func macedonianCyrillic(_ text: String) -> String {
        let pairs = ["dzh": "џ", "dž": "џ", "dz": "ѕ", "zh": "ж", "lj": "љ", "nj": "њ",
                     "ch": "ч", "sh": "ш", "gj": "ѓ", "kj": "ќ"]
        let letters = Dictionary(uniqueKeysWithValues: zip(
            "abvgdezijklmnoprstufhcčšžќѓćđ", "абвгдезијклмнопрстуфхцчшжќѓќѓ"
        ))
        let normalized = text.replacingOccurrences(of: #"(?i)\bsto\b"#, with: "што", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bvcera\b"#, with: "вчера", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bparcinja\b"#, with: "парчиња", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bobjeka\b"#, with: "облека", options: .regularExpression)
        var remaining = normalized[...]
        var result = ""
        while let first = remaining.first {
            let prefix = remaining.prefix(3).lowercased()
            let length = pairs[String(prefix)] != nil ? 3 : 2
            let pair = String(remaining.prefix(length)).lowercased()
            if let replacement = pairs[pair] {
                result += first.isUppercase ? replacement.uppercased() : replacement
                remaining = remaining.dropFirst(length)
            } else {
                let lower = first.lowercased().first ?? first
                if let replacement = letters[lower] {
                    result += first.isUppercase ? replacement.uppercased() : String(replacement)
                } else {
                    result.append(first)
                }
                remaining = remaining.dropFirst()
            }
        }
        return result
    }

    static func prepareSettingsLanguages() async {
        let supported = TranslateLanguage.allLanguages()
        let languages = [AppLanguage.selected] + AppLanguage.allCases.filter { $0 != AppLanguage.selected }
        for language in languages {
            guard !Task.isCancelled else { return }
            let target = TranslateLanguage(rawValue: language.rawValue)
            guard supported.contains(target), needsDownload(target) else { continue }

            let translator = Translator.translator(
                options: TranslatorOptions(sourceLanguage: .english, targetLanguage: target)
            )
            // Chat can retry a missing model on demand if preloading fails.
            try? await waitForDownload(using: translator)
        }
    }

    private static func needsDownload(_ language: TranslateLanguage) -> Bool {
        language != .english && !ModelManager.modelManager().isModelDownloaded(
            TranslateRemoteModel.translateRemoteModel(language: language)
        )
    }

    static func translate(
        _ texts: [String], from source: String, to target: String, downloading: (Bool) -> Void
    ) async throws -> [String] {
        guard source != target else { return texts }
        let languages = TranslateLanguage.allLanguages()
        let from = TranslateLanguage(rawValue: source)
        let to = TranslateLanguage(rawValue: target)
        guard languages.contains(from), languages.contains(to) else { throw WardrobeChatTranslation.unavailable }
        let translator = Translator.translator(options: TranslatorOptions(sourceLanguage: from, targetLanguage: to))
        do {
            if [from, to].contains(where: needsDownload) {
                downloading(true)
                try await waitForDownload(using: translator)
                downloading(false)
            }
            var results: [String] = []
            for text in texts {
                try Task.checkCancellation()
                results.append(text.isEmpty ? text : try await translator.translate(text))
            }
            try Task.checkCancellation()
            return results
        } catch let error as WardrobeChatTranslation {
            throw error
        } catch {
            try Task.checkCancellation()
            throw WardrobeChatTranslation.unavailable
        }
    }

    private static func waitForDownload(using translator: Translator) async throws {
        try Task.checkCancellation()
        let (events, completion) = AsyncThrowingStream<Void, Error>.makeStream()
        let conditions = ModelDownloadConditions(allowsCellularAccess: false, allowsBackgroundDownloading: true)
        translator.downloadModelIfNeeded(with: conditions) { error in
            if let error {
                completion.finish(throwing: error)
            } else {
                completion.finish()
            }
        }
        let timeout = Task {
            do {
                try await Task.sleep(for: .seconds(90))
                completion.finish(throwing: WardrobeChatTranslation.downloadTimedOut)
            } catch {
                // ML Kit reported completion or the chat stopped waiting.
            }
        }
        defer {
            timeout.cancel()
            completion.finish()
        }
        // Stopping the wait leaves ML Kit free to finish caching the model.
        var iterator = events.makeAsyncIterator()
        _ = try await iterator.next()
        try Task.checkCancellation()
    }
}
