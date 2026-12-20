import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

@Observable
final class ClothingEditorModel {
    var draft: ClothingDraft
    var photo: ClothingPhoto?
    var isLoading = false
    var message: String?
    var isAnalyzing = false
    private(set) var isSaving = false
    private(set) var translatedText: ClothingText?
    private var englishText: ClothingText?
    private var translatedLanguage: String?
    var duplicatePhoto: ClothingItem?
    private let item: ClothingItem?
    private let repository: any ClothingRepository
    private let ai: any ClothingAnalyzing
    private var importTask: Task<Void, Never>?

    var availability: AIAvailability { ai.availability }

    private let isolation: any ForegroundIsolating

    init(item: ClothingItem?, repository: any ClothingRepository, isolation: any ForegroundIsolating, ai: any ClothingAnalyzing) {
        self.item = item
        self.repository = repository
        self.ai = ai
        self.isolation = isolation
        draft = ClothingDraft(item: item)
    }

    func setPhoto(_ data: Data, alreadyNormalized: Bool) async throws {
        let normalized = alreadyNormalized
            ? data
            : try await Task.detached(priority: .userInitiated) { try PhotoEncoding.normalize(data) }.value
        try Task.checkCancellation()
        photo = ClothingPhoto(original: normalized)
        let cutout = try? await isolation.isolate(normalized)
        try Task.checkCancellation()
        photo?.cutout = cutout
    }

    func analyze(categoryOnly: Bool = false) async throws {
        guard let photo else { return }
        let status = availability
        guard status == .available else { throw WardrobeAIError.unavailable(status) }
        var suggested: ClothingDraft
        if let cutout = photo.cutout {
            do {
                suggested = try await ai.analyzeClothing(image: cutout)
                if suggested.category == .other,
                   let original = try? await ai.analyzeClothing(image: photo.original),
                   original.category != .other {
                    suggested = original
                }
            } catch WardrobeAIError.garmentNotRecognized {
                try Task.checkCancellation()
                suggested = try await ai.analyzeClothing(image: photo.original)
            }
        } else {
            suggested = try await ai.analyzeClothing(image: photo.original)
        }
        try Task.checkCancellation()
        if categoryOnly {
            draft.category = suggested.category
            return
        }
        if suggested.name.isEmpty {
            suggested.name = suggested.hasEnglishAnalysis == true
                ? AppLanguage.english.resolve(suggested.category.title)
                : draft.name
        }
        if suggested.primaryColor.isEmpty, suggested.hasEnglishAnalysis != true {
            suggested.primaryColor = draft.primaryColor
        }
        let language = AppLanguage.selected.rawValue
        let original = suggested.text
        let localized: ClothingText?
        if suggested.hasEnglishAnalysis == true, language != "en" {
            localized = try? await original.translated(from: "en", to: language)
        } else {
            localized = nil
        }
        try Task.checkCancellation()
        // Publish the suggestion once, after its display text is ready.
        if let localized {
            suggested.text = localized
        }
        englishText = localized == nil ? nil : original
        translatedText = localized
        translatedLanguage = localized == nil ? nil : language
        draft = suggested
    }

    func translateDraft() async {
        let language = AppLanguage.selected.rawValue
        let original = draft.text
        guard !isSaving, draft.hasEnglishAnalysis == true, translatedText == nil, language != "en",
              let translated = try? await original.translated(from: "en", to: language),
              !Task.isCancelled, !isSaving, draft.text == original, translatedText == nil else { return }
        englishText = original
        translatedText = translated
        translatedLanguage = language
        draft.text = translated
    }

    func importSelection(_ selection: PhotosPickerItem?) {
        guard let selection else { return }
        startImport {
            guard let data = try await selection.loadTransferable(type: Data.self)
            else { throw PhotoProcessingError.unreadable }
            return data
        }
    }

    func importCameraResult(_ result: Result<Data?, PhotoProcessingError>) {
        switch result {
        case .success(let data?): startImport { data }
        case .success(nil): break
        case .failure(let error): message = error.localizedDescription
        }
    }

    func reprocessPhoto(at url: URL) {
        startImport(alreadyNormalized: true) {
            try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
        }
    }

    private func startImport(alreadyNormalized: Bool = false, _ load: @escaping @MainActor () async throws -> Data) {
        importTask?.cancel()
        isAnalyzing = false
        isLoading = true
        message = nil
        importTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    isLoading = false
                    isAnalyzing = false
                }
            }
            do {
                try await setPhoto(load(), alreadyNormalized: alreadyNormalized)
                if item == nil, draft.name.isEmpty || draft.category == .other, availability == .available {
                    isLoading = false
                    isAnalyzing = true
                    try await analyze(categoryOnly: !draft.name.isEmpty)
                }
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    func startAnalysis() {
        importTask?.cancel()
        isAnalyzing = true
        message = nil
        importTask = Task {
            defer { if !Task.isCancelled { isAnalyzing = false } }
            do { try await analyze() }
            catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }

    func cancelProcessing() {
        importTask?.cancel()
        isAnalyzing = false
        isLoading = false
        isSaving = false
    }

    func authorizeCamera() async -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            message = AppLanguage.current.resolve("A camera is unavailable on this device. Choose a photo instead.")
            return false
        }
        let authorized = await AVCaptureDevice.requestAccess(for: .video)
        if !authorized { message = AppLanguage.current.resolve("Allow camera access in Settings, or choose a photo.") }
        return authorized
    }

    func startSave(allowDuplicate: Bool = false, onSaved: @escaping @MainActor () -> Void) {
        guard !isSaving else { return }
        isSaving = true
        importTask = Task {
            defer { if !Task.isCancelled { isSaving = false } }
            if await save(allowDuplicate: allowDuplicate) { onSaved() }
        }
    }

    private func save(allowDuplicate: Bool) async -> Bool {
        do {
            if !allowDuplicate, let photo,
               let match = try repository.matchingPhoto(photo.original, excluding: item?.id) {
                duplicatePhoto = match
                return false
            }
            var savedDraft = draft
            if let englishText, let translatedText, let translatedLanguage {
                var text = englishText
                let fields: [WritableKeyPath<ClothingText, String>] = [
                    \.name, \.primaryColor, \.secondaryColors, \.description
                ]
                let changed = fields.filter { draft.text[keyPath: $0] != translatedText[keyPath: $0] }
                if !changed.isEmpty {
                    let edits = try await WardrobeChatTranslation.translate(
                        changed.map { draft.text[keyPath: $0] }, from: translatedLanguage, to: "en"
                    ) { _ in }
                    for (field, value) in zip(changed, edits) { text[keyPath: field] = value }
                }
                savedDraft.text = text
            }
            try Task.checkCancellation()
            try repository.save(savedDraft, photo: photo, editing: item)
            return true
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
            return false
        }
    }
}
