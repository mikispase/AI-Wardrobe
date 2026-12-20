import SwiftUI

struct SettingsView: View {
    @State private var transferModel: WardrobeTransferModel
    @State private var presentsImporter = false
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.english
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: SettingsModel

    init(ai: any ClothingAnalyzing, transfer: WardrobeTransferService) {
        _transferModel = State(initialValue: WardrobeTransferModel(transfer: transfer))
        _model = State(initialValue: SettingsModel(ai: ai))
    }

    var body: some View {
        List {
            Picker("Language", selection: $language) {
                ForEach(AppLanguage.allCases) { option in
                    Text(verbatim: option.name).tag(option)
                }
            }
            .pickerStyle(.navigationLink)

            Section("Apple Intelligence") {
                Label(model.status.message, systemImage: model.status == .available ? "sparkles" : "info.circle")
                Button("Check Availability") { model.refreshAvailability() }
            }
            WardrobeTransferSection(model: transferModel, presentsImporter: $presentsImporter)
            Section("Privacy") {
                Label("Wardrobe data and photos are stored on this device.", systemImage: "lock")
                Label("Clothing recognition and outfit generation run on this device.", systemImage: "iphone")
            }
        }
        .modifier(WardrobeTransferPresentation(model: transferModel, presentsImporter: $presentsImporter))
        .navigationTitle(language.resolve("Settings"))
        .onAppear { model.refreshAvailability() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshAvailability() }
        }
    }
}
