import PhotosUI
import SwiftUI

struct ClothingEditor: View {
    let item: ClothingItem?
    let repository: any ClothingRepository
    let images: any ImageStoring
    let ai: any ClothingAnalyzing
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: ClothingEditorModel
    @State private var selection: PhotosPickerItem?
    @State private var camera = false
    @State private var availability: AIAvailability = .unavailable
    @State private var existingItem: ClothingItem?

    init(item: ClothingItem?, repository: any ClothingRepository, images: any ImageStoring, isolation: any ForegroundIsolating = VisionForegroundIsolation(), ai: any ClothingAnalyzing = FoundationModelsService()) {
        self.item = item
        self.repository = repository
        self.images = images
        self.ai = ai
        _model = State(initialValue: ClothingEditorModel(item: item, repository: repository, isolation: isolation, ai: ai))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Photo") {
                    if let photo = model.photo {
                        ZStack {
                            if let cutout = photo.cutout, let image = UIImage(data: cutout) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .accessibilityLabel("Clothing photo without background")
                            } else {
                                VStack(spacing: 8) {
                                    Image(systemName: "hanger").font(.title).accessibilityHidden(true)
                                    if !model.isLoading { Text("No background-free preview") }
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 240)
                        .background(.quaternary, in: .rect(cornerRadius: 12))
                        .overlay {
                            if model.isAnalyzing { ClothingAnalysisOverlay() }
                        }
                    } else if let item {
                        ClothingPhotoView(item: item, images: images).frame(height: 200)
                        if item.cutoutPath == nil && !model.isLoading {
                            Button("Remove Background from Saved Photo", systemImage: "scissors") {
                                model.reprocessPhoto(at: images.url(for: item.imagePath))
                            }
                        }
                    }
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label("Choose Photo", systemImage: "photo")
                    }
                    Button("Take Photo", systemImage: "camera") { Task { camera = await model.authorizeCamera() } }
                    if model.isLoading {
                        ProgressView("Preparing photo")
                        Button("Cancel Processing") { model.cancelProcessing() }
                    }
                    if model.isAnalyzing {
                        HStack(spacing: 12) {
                            ProgressView()
                                .accessibilityHidden(true)
                            Text("Analyzing clothing")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Button("Cancel Analysis", action: model.cancelProcessing)
                                .buttonStyle(.borderless)
                        }
                    } else if model.photo != nil && !model.isLoading {
                        if availability == .available {
                            Button("Analyze Photo", systemImage: "sparkles") { model.startAnalysis() }
                        } else {
                            Text(availability.message).font(.footnote).foregroundStyle(.secondary)
                            Button("Check Availability") { availability = model.availability }
                        }
                    }
                    if let message = model.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .disabled(model.isSaving)
                Section("Details") {
                    TextField("Name", text: $model.draft.name)
                    Picker("Category", selection: $model.draft.category) {
                        ForEach(ClothingCategory.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Primary Color", text: $model.draft.primaryColor)
                    TextField("Secondary Colors, separated by commas", text: $model.draft.secondaryColors)
                    Picker("Style", selection: $model.draft.style) {
                        ForEach(ClothingStyle.allCases) { Text($0.title).tag($0) }
                    }
                    TextField("Description", text: $model.draft.description, axis: .vertical)
                    if model.translatedText != nil {
                        ClothingTranslationAttribution()
                    }
                }
                .disabled(model.isAnalyzing || model.isSaving)
                Section("Suitable Seasons") {
                    ForEach(Season.allCases) { season in
                        Toggle(isOn: Binding(
                            get: { model.draft.seasons.contains(season) },
                            set: { enabled in
                                if enabled { model.draft.seasons.insert(season) }
                                else { model.draft.seasons.remove(season) }
                            }
                        )) { Text(season.title) }
                    }
                }
                .disabled(model.isAnalyzing || model.isSaving)
            }
            .navigationTitle(item == nil ? "Add Clothing" : "Edit Clothing")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { model.startSave { dismiss() } }
                        .disabled(model.isLoading || model.isAnalyzing || model.isSaving)
                }
            }
            .onChange(of: selection) { _, value in model.importSelection(value) }
            .fullScreenCover(isPresented: $camera) {
                WardrobeCamera { result in
                    camera = false
                    model.importCameraResult(result)
                }
                .ignoresSafeArea()
            }
            .alert("Photo Already in Wardrobe", isPresented: Binding(
                get: { model.duplicatePhoto != nil },
                set: { if !$0 { model.duplicatePhoto = nil } }
            ), presenting: model.duplicatePhoto) { match in
                Button("View Existing") { existingItem = match }
                Button(item == nil ? "Add Anyway" : "Save Anyway") {
                    model.startSave(allowDuplicate: true) { dismiss() }
                }
                Button("Cancel", role: .cancel) {}
            } message: { match in
                Text("This photo is already used by “\(match.name)”.")
            }
            .sheet(item: $existingItem) { match in
                NavigationStack {
                    ClothingDetail(item: match, repository: repository, images: images, ai: ai)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { existingItem = nil }
                            }
                        }
                }
            }
            .onAppear { availability = model.availability }
            .task { if item != nil { await model.translateDraft() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { availability = model.availability }
            }
            .onDisappear(perform: model.cancelProcessing)
        }
    }
}

private struct ClothingAnalysisOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let accent = Color(red: 0.32, green: 0.92, blue: 0.73)

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(accent.opacity(0.72), lineWidth: 1)
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        scanLine
                            .phaseAnimator([false, true]) { content, atBottom in
                                content.position(
                                    x: geometry.size.width / 2,
                                    y: geometry.size.height * (atBottom ? 0.91 : 0.09)
                                )
                            } animation: { _ in
                                .easeInOut(duration: 1.45)
                            }
                    }
                    .padding(.horizontal, 10)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var scanLine: some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [accent.opacity(0.25), accent, .white, accent, accent.opacity(0.25)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 2)
            .shadow(color: reduceTransparency ? .clear : accent.opacity(0.8), radius: 5)
            .background {
                if !reduceTransparency {
                    LinearGradient(
                        colors: [.clear, accent.opacity(0.25), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 32)
                }
            }
    }
}
