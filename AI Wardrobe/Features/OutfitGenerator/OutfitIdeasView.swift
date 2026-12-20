import SwiftData
import SwiftUI

struct OutfitIdeasView: View {
    let model: OutfitGeneratorModel
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let onSave: () -> Void

    @Query private var wardrobe: [ClothingItem]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.isGenerating {
                OutfitGenerationPreview(onCancel: model.cancel)
            } else if model.results.isEmpty {
                ContentUnavailableView {
                    Label("No Outfit Ideas", systemImage: "hanger")
                } description: {
                    if let message = model.message { Text(message) }
                } actions: {
                    Button("Generate Again") { model.regenerate() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.availability != .available)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        preferencesSummary
                        if let message = model.message {
                            Text(message).font(.subheadline).foregroundStyle(.secondary)
                        }
                        ForEach(model.results) { suggestion in
                            OutfitIdeaCard(
                                suggestion: suggestion, preferences: model.generationPreferences, outfits: outfits,
                                images: images, wardrobe: wardrobe, regenerate: model.regenerate, onSave: onSave
                            )
                        }
                    }
                    .frame(maxWidth: 660)
                    .padding()
                    .frame(maxWidth: .infinity)
                }
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Outfit Ideas")
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: model.results.map(\.id))
        .onDisappear {
            if model.isGenerating { model.cancel() }
        }
    }

    private var preferencesSummary: some View {
        let preferences = model.generationPreferences
        let summary = [
            AppLanguage.current.resolve(preferences.occasion.title),
            AppLanguage.current.resolve(preferences.weather.title),
            AppLanguage.current.resolve(preferences.season.title)
        ].formatted(.list(type: .and).locale(AppLanguage.current.locale))
        return Label(summary, systemImage: "slider.horizontal.3")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

private struct OutfitIdeaCard: View {
    let suggestion: OutfitSuggestion
    let preferences: OutfitPreferences
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let wardrobe: [ClothingItem]
    let regenerate: () -> Void
    let onSave: () -> Void

    var body: some View {
        let ids = Set(suggestion.clothingIDs)
        NavigationLink {
            OutfitResultView(
                suggestion: suggestion, preferences: preferences, outfits: outfits, images: images,
                regenerate: regenerate, onSave: onSave
            )
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(suggestion.name).font(.title3.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                OutfitCollage(items: wardrobe.filter { ids.contains($0.id) }, images: images)
                if !suggestion.explanation.isEmpty {
                    Text(suggestion.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .background(.background, in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}
