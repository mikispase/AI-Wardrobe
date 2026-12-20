import SwiftUI
import UniformTypeIdentifiers

struct WardrobeTransferSection: View {
    let model: WardrobeTransferModel
    @Binding var presentsImporter: Bool

    var body: some View {
        Section {
            Button("Export Wardrobe", systemImage: "square.and.arrow.up") { model.prepareExport() }
                .disabled(model.progress != nil)
            Button("Import Wardrobe", systemImage: "square.and.arrow.down") { presentsImporter = true }
                .disabled(model.progress != nil)
            if let progress = model.progress { ProgressView { Text(progress) } }
            if let importResult = model.importResult {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Import Complete").font(.headline)
                    Text("Clothing added: \(importResult.clothing)")
                    Text("Outfits added: \(importResult.outfits)")
                    Text("Calendar entries added: \(importResult.history)")
                    if importResult.plans > 0 { Text("Planned outfits added: \(importResult.plans)") }
                    if importResult.skipped > 0 { Text("Existing records skipped: \(importResult.skipped)") }
                }
                .font(.subheadline)
            }
        } header: {
            Text("Wardrobe Transfer")
        } footer: {
            Text("Move clothing, photos, outfits, and calendar history using a backup file.")
        }
    }
}

struct WardrobeTransferPresentation: ViewModifier {
    @Bindable var model: WardrobeTransferModel
    @Binding var presentsImporter: Bool

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $presentsImporter, allowedContentTypes: [.data]) { result in
            model.handleImportFile(result)
        }
        .sheet(item: $model.sheet, onDismiss: model.cleanupFile) { item in
            switch item {
            case .export(let file):
                NavigationStack {
                    List {
                        Section {
                            ShareLink(item: file.url) {
                                Label("Share Backup File", systemImage: "square.and.arrow.up")
                            }
                        } footer: {
                            Text("Choose AirDrop to send the backup to another Apple device, or Save to Files to keep a copy.")
                        }
                    }
                    .navigationTitle("Wardrobe Backup")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Done") { model.sheet = nil } }
                    }
                }
            case .preview(let preview):
                WardrobeImportConfirmation(model: model, preview: preview)
            }
        }
        .alert("Wardrobe Transfer", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct WardrobeImportConfirmation: View {
    let model: WardrobeTransferModel
    let preview: WardrobeImportPreview
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let manifest = preview.manifest
                Section("Backup Contents") {
                    TransferCountRow(title: "Clothing Items", count: manifest.clothing.count)
                    TransferCountRow(title: "Saved Outfits", count: manifest.outfits.count)
                    TransferCountRow(title: "Calendar Entries", count: manifest.history.count)
                    if let plans = manifest.plans, !plans.isEmpty {
                        TransferCountRow(title: "Planned Outfits", count: plans.count)
                    }
                }
                Section {
                    if model.isImporting {
                        ProgressView("Importing wardrobe")
                    } else {
                        Button("Import Wardrobe") { model.importWardrobe(preview) }
                    }
                    if let errorMessage = model.importError {
                        Text(errorMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Your existing records will be kept. Items already in your wardrobe will be skipped.")
                }
            }
            .navigationTitle("Import Wardrobe")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(model.isImporting)
                }
            }
        }
        .interactiveDismissDisabled(model.isImporting)
    }
}

private struct TransferCountRow: View {
    let title: LocalizedStringKey
    let count: Int

    var body: some View {
        LabeledContent(title) { Text(count, format: .number) }
    }
}
