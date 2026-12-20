import SwiftUI

struct SettingsView: View {
    let transfer: WardrobeTransferService
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: SettingsModel

    init(ai: any ClothingAnalyzing, transfer: WardrobeTransferService) {
        self.transfer = transfer
        _model = State(initialValue: SettingsModel(ai: ai))
    }

    var body: some View {
        List {
            Section("Apple Intelligence") {
                Label(model.status.message, systemImage: model.status == .available ? "sparkles" : "info.circle")
                Button("Check Availability") { model.refreshAvailability() }
            }
            WardrobeTransferSection(transfer: transfer)
            Section("Privacy") {
                Label("Wardrobe data and photos are stored on this device.", systemImage: "lock")
                Label("Clothing recognition and outfit generation run on this device.", systemImage: "iphone")
            }
        }
        .navigationTitle("Settings")
        .onAppear { model.refreshAvailability() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshAvailability() }
        }
    }
}
