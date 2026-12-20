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

    func analyze() async throws {
        guard let photo else { return }
        let status = availability
        guard status == .available else { throw WardrobeAIError.unavailable(status) }
        var suggested: ClothingDraft
        if let cutout = photo.cutout {
            do {
                suggested = try await ai.analyzeClothing(image: cutout)
            } catch WardrobeAIError.garmentNotRecognized {
                try Task.checkCancellation()
                suggested = try await ai.analyzeClothing(image: photo.original)
            }
        } else {
            suggested = try await ai.analyzeClothing(image: photo.original)
        }
        try Task.checkCancellation()
        if suggested.name.isEmpty { suggested.name = draft.name }
        if suggested.primaryColor.isEmpty { suggested.primaryColor = draft.primaryColor }
        draft = suggested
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
                if item == nil, draft.name.isEmpty, availability == .available {
                    isLoading = false
                    isAnalyzing = true
                    try await analyze()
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
    }

    func authorizeCamera() async -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            message = String(localized: "A camera is unavailable on this device. Choose a photo instead.")
            return false
        }
        let authorized = await AVCaptureDevice.requestAccess(for: .video)
        if !authorized { message = String(localized: "Allow camera access in Settings, or choose a photo.") }
        return authorized
    }

    func save(allowDuplicate: Bool = false) -> Bool {
        do {
            if !allowDuplicate, let photo,
               let match = try repository.matchingPhoto(photo.original, excluding: item?.id) {
                duplicatePhoto = match
                return false
            }
            try repository.save(draft, photo: photo, editing: item)
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
