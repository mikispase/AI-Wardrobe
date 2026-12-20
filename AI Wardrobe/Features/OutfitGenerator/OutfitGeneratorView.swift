import SwiftData
import SwiftUI

struct OutfitGeneratorView: View {
    let outfits: any OutfitRepository
    let images: any ImageStoring
    private let close: () -> Void
    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @Environment(\.scenePhase) private var scenePhase
    @State private var availability: AIAvailability = .unavailable
    @State private var model: OutfitGeneratorModel
    @State private var showingIdeas = false
    @State private var weather: OutfitWeatherModel
    @State private var editingWeatherKey = false

    init(
        clothing: any ClothingRepository,
        outfits: any OutfitRepository,
        images: any ImageStoring,
        ai: any OutfitGenerating,
        weatherService: any CurrentWeatherProviding = OpenWeatherService(),
        close: @escaping () -> Void
    ) {
        self.outfits = outfits
        self.images = images
        _weather = State(initialValue: OutfitWeatherModel(service: weatherService))
        self.close = close
        _model = State(initialValue: OutfitGeneratorModel(clothing: clothing, ai: ai, wearHistory: outfits))
    }

    private var canGenerate: Bool {
        availability == .available && !model.isGenerating && !weather.isLoading
    }

    var body: some View {
        Group {
            if model.isGenerating {
                OutfitGenerationPreview(onCancel: model.cancel)
            } else {
                preferencesForm
            }
        }
        .navigationTitle("Generate Outfit")
        .navigationDestination(isPresented: $showingIdeas) {
            OutfitIdeasView(model: model, outfits: outfits, images: images, onSave: close)
        }
        .onChange(of: model.results.map(\.id)) { _, ids in
            if !ids.isEmpty { showingIdeas = true }
        }
        .onChange(of: showingIdeas) { _, isPresented in
            if !isPresented { model.cancel() }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark", action: close)
            }
            if !model.isGenerating {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        if weather.hasKey { weather.load(onWeather: model.applyWeather) }
                        else { editingWeatherKey = true }
                    } label: {
                        if weather.isLoading {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "location")
                        }
                    }
                    .accessibilityLabel(weather.hasKey ? "Use Current Weather" : "Add OpenWeather Key")
                    .disabled(weather.isLoading)

                    Button("Generate Outfits", systemImage: "sparkles") { model.generate() }
                    .disabled(!canGenerate)
                }
            }
        }
        .onAppear {
            availability = model.availability
            weather.refreshKey()
        }
        .sheet(isPresented: $editingWeatherKey, onDismiss: weather.refreshKey) {
            OpenWeatherKeyEditor(store: weather.keys, hasExistingKey: weather.hasKey)
        }
        .onDisappear {
            if !showingIdeas { model.cancel() }
            weather.cancel()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { availability = model.availability }
        }
        .onChange(of: items.map(\.id)) { _, ids in
            if let required = model.preferences.requiredID, !ids.contains(required) { model.preferences.requiredID = nil }
        }
    }
    @ViewBuilder
    private var preferencesForm: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Occasion", selection: $model.preferences.occasion) {
                    ForEach(Occasion.allCases) { Text($0.title).tag($0) }
                }
                Picker("Season", selection: $model.preferences.season) {
                    ForEach(Season.allCases) { Text($0.title).tag($0) }
                }
                .disabled(weather.isLoading)
                TextField("Preferred Color (Optional)", text: $model.preferences.preferredColor)
                Picker("Include Clothing", selection: $model.preferences.requiredID) {
                    Text("Any Item").tag(UUID?.none)
                    ForEach(items) { Text($0.name).tag(Optional($0.id)) }
                }
                Toggle("Avoid Recently Worn", isOn: $model.preferences.avoidRecentlyWorn)
            } header: {
                Text("Preferences")
            } footer: {
                if model.preferences.avoidRecentlyWorn {
                    Text("Prefer outfits you haven’t logged in the past seven days.")
                }
            }
            Section("Weather") {
                Picker("Weather", selection: $model.preferences.weather) {
                    ForEach(Weather.allCases) { Text($0.title).tag($0) }
                }
                .disabled(weather.isLoading)
                if weather.isLoading {
                    ProgressView("Getting local weather")
                    Button("Cancel Weather Lookup", action: weather.cancel)
                } else {
                    Button {
                        weather.load(onWeather: model.applyWeather)
                    } label: {
                        Label(weather.snapshot == nil ? "Use Current Weather" : "Refresh Current Weather", systemImage: "location")
                    }
                    .disabled(!weather.hasKey)
                    Button(weather.hasKey ? "Manage OpenWeather Key" : "Add OpenWeather Key", systemImage: "key") {
                        editingWeatherKey = true
                    }
                }
                if let currentWeather = weather.snapshot { CurrentWeatherDetails(weather: currentWeather) }
                if let weatherMessage = weather.message { Text(weatherMessage).font(.footnote).foregroundStyle(.secondary) }
            }
            Section {
                Button("Generate Outfits", systemImage: "sparkles") { model.generate() }
                    .disabled(!canGenerate)
                if availability != .available {
                    Text(availability.message).foregroundStyle(.secondary)
                    Button("Check Availability") { availability = model.availability }
                }
                if let message = model.message, model.results.isEmpty {
                    Text(message).foregroundStyle(.secondary)
                }
            }
        }
    }

}

struct OutfitGenerationPreview: View {
    let onCancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 22) {
            Group {
                if reduceMotion {
                    OutfitGenerationTiles(active: nil)
                } else {
                    OutfitGenerationTiles(active: 0)
                        .phaseAnimator([0, 1, 2]) { _, active in
                            OutfitGenerationTiles(active: active)
                        } animation: { _ in
                            .easeInOut(duration: 0.65)
                        }
                }
            }
            .accessibilityHidden(true)

            Text("Putting outfits together")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)

            Button("Cancel Generation", action: onCancel)
                .buttonStyle(.bordered)
        }
        .padding(24)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

private struct OutfitGenerationTiles: View {
    let active: Int?
    private let symbols = ["tshirt", "hanger", "shoe"]
    private let highlight = Color(red: 0.13, green: 0.63, blue: 0.49)

    var body: some View {
        HStack(spacing: 10) {
            ForEach(symbols.indices, id: \.self) { index in
                let isActive = active == index
                Image(systemName: symbols[index])
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(isActive ? highlight : .secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 98)
                    .background {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(isActive ? highlight.opacity(0.16) : Color.secondary.opacity(0.08))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(highlight.opacity(isActive ? 0.55 : 0), lineWidth: 1)
                    }
                    .scaleEffect(isActive ? 1.04 : 0.96)
                    .offset(y: isActive ? -3 : 0)
            }
        }
        .padding(.top, 6)
    }
}

private struct CurrentWeatherDetails: View {
    let weather: CurrentOutfitWeather

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                if weather.locality.isEmpty { Text("Current Location") }
                else { Text(weather.locality) }
            } icon: {
                Image(systemName: weather.symbolName)
                    .accessibilityHidden(true)
            }
            .font(.headline)
            Text(weather.condition)
                .foregroundStyle(.secondary)
            LabeledContent("Temperature", value: OutfitWeatherModel.displayTemperature(weather.temperature))
            LabeledContent("Feels Like", value: OutfitWeatherModel.displayTemperature(weather.apparentTemperature))
            Text("Updated \(weather.observedAt, format: .dateTime.hour().minute())")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let homepage = URL(string: "https://openweathermap.org") {
                Link("Weather data by OpenWeather", destination: homepage)
                    .font(.caption)
                    .padding(.vertical, 4)
            }
        }
    }
}

private struct OpenWeatherKeyEditor: View {
    let hasExistingKey: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var model: OpenWeatherKeyModel

    init(store: OpenWeatherKeyStore, hasExistingKey: Bool) {
        self.hasExistingKey = hasExistingKey
        _model = State(initialValue: OpenWeatherKeyModel(store: store))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    SecureField("API Key", text: $model.key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("Stored in Keychain on this iPhone. OpenWeather receives your approximate location when you request current weather.")
                }
                if hasExistingKey {
                    Button("Remove Saved Key", role: .destructive) {
                        if model.remove() { dismiss() }
                    }
                }
                if let message = model.message { Text(message).foregroundStyle(.secondary) }
            }
            .navigationTitle("OpenWeather Key")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if model.save() { dismiss() } }
                        .disabled(!model.canSave)
                }
            }
        }
    }
}

struct OutfitCollage: View {
    let items: [ClothingItem]
    let images: any ImageStoring
    @Environment(\.dynamicTypeSize) private var textSize

    private var ordered: [ClothingItem] {
        OutfitSlot.allCases.flatMap { slot in items.filter { $0.category.outfitSlot == slot } }
            + items.filter { $0.category.outfitSlot == nil }
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 8) {
            ForEach(ordered) { item in
                LocalizedClothingDetails(item: item) { details, translated in
                    VStack(alignment: .leading, spacing: 4) {
                        ClothingPhotoView(item: item, images: images)
                            .aspectRatio(1.1, contentMode: .fit)
                        Text(details.name).font(.caption).foregroundStyle(.secondary)
                        if translated { ClothingTranslationAttribution() }
                    }
                }
            }
        }
    }
}
