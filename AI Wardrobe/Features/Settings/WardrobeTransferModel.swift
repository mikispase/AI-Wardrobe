import Foundation
import Observation

enum TransferSheet: Identifiable {
    case export(WardrobeArchiveFile)
    case preview(WardrobeImportPreview)

    var id: URL {
        switch self {
        case .export(let file): file.url
        case .preview(let preview): preview.file.url
        }
    }
}

@Observable
final class WardrobeTransferModel {
    var sheet: TransferSheet?
    var errorMessage: String?
    private(set) var importResult: WardrobeImportResult?
    private(set) var progress: LocalizedStringResource?
    private(set) var isImporting = false
    private(set) var importError: String?

    private let transfer: WardrobeTransferService
    private var stagedFile: WardrobeArchiveFile?

    init(transfer: WardrobeTransferService) { self.transfer = transfer }

    func prepareExport() {
        progress = "Preparing backup"
        Task {
            defer { progress = nil }
            do {
                let file = try await transfer.export()
                stagedFile = file
                sheet = .export(file)
            } catch { errorMessage = error.localizedDescription }
        }
    }

    func handleImportFile(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url): prepareImport(from: url)
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    func importWardrobe(_ preview: WardrobeImportPreview) {
        guard !isImporting else { return }
        importError = nil
        isImporting = true
        Task {
            defer { isImporting = false }
            do {
                importResult = try await transfer.importWardrobe(preview)
                sheet = nil
            } catch { importError = error.localizedDescription }
        }
    }

    func cleanupFile() {
        stagedFile?.remove()
        stagedFile = nil
        importError = nil
    }

    private func prepareImport(from url: URL) {
        progress = "Checking backup"
        importResult = nil
        Task {
            defer { progress = nil }
            do {
                let preview = try await transfer.prepareImport(from: url)
                stagedFile = preview.file
                sheet = .preview(preview)
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
