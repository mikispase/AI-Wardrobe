import SwiftData
import SwiftUI

struct HomeView: View {
    let clothing: any ClothingRepository
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let ai: any ClothingAnalyzing
    let openOutfitSheet: (OutfitSheet) -> Void
    let showAllClothing: () -> Void
    let showCategories: () -> Void
    let showSaved: () -> Void

    @Query(sort: \ClothingItem.createdAt, order: .reverse) private var items: [ClothingItem]
    @Query(sort: \Outfit.createdAt, order: .reverse) private var saved: [Outfit]

    @State private var isGenerateButtonVisible = true

    private var categories: [ClothingCategory] { HomeViewModel.categories(in: items) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero
                HomePlannedOutfits(outfits: saved, wardrobe: items, images: images)
                statistics
                recentClothing
                savedOutfits
            }
            .frame(maxWidth: 720)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .background(Color(uiColor: .systemGroupedBackground))
        .overlay(alignment: .bottomTrailing) {
            chatButton
                .padding(16)
        }
        .navigationTitle("AI Wardrobe")
        .toolbar {
            if !isGenerateButtonVisible {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Generate Outfit", systemImage: "sparkles") { openOutfitSheet(.generator) }
                }
            }
        }
    }

    private var chatButton: some View {
        Button {
            openOutfitSheet(.chat)
        } label: {
            Image(systemName: "apple.intelligence")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(width: 60, height: 60)
                .background(Color(uiColor: .label), in: .circle)
                .contentShape(.circle)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Wardrobe Chat")
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "hanger")
                .font(.title2.weight(.medium))
                .accessibilityHidden(true)
            Text("Style your wardrobe")
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Button("Generate Outfit", systemImage: "sparkles") { openOutfitSheet(.generator) }
                .buttonStyle(.borderedProminent)
                .onScrollVisibilityChange(threshold: 0.01) { isVisible in
                    isGenerateButtonVisible = isVisible
                }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { secondaryActions }
                VStack(alignment: .leading, spacing: 8) { secondaryActions }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(.background, in: .rect(cornerRadius: 24))
    }

    @ViewBuilder private var secondaryActions: some View {
        Button("Create Outfit", systemImage: "plus") { openOutfitSheet(.manual) }
            .buttonStyle(.bordered)
        Button("Calendar", systemImage: "calendar") { openOutfitSheet(.calendar) }
            .buttonStyle(.bordered)
    }

    private var statistics: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { statisticTiles }
            VStack(spacing: 8) { statisticTiles }
        }
    }

    @ViewBuilder private var statisticTiles: some View {
        HomeStatisticTile(title: "Clothing Items", count: items.count, action: showAllClothing)
        HomeStatisticTile(title: "Categories", count: categories.count, action: showCategories)
        HomeStatisticTile(title: "Saved Outfits", count: saved.count, action: showSaved)
    }

    private var recentClothing: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionHeader(title: "Recently Added", actionTitle: "View Wardrobe", action: showAllClothing)
            if items.isEmpty {
                Text("Your latest additions will appear here.").foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(items.prefix(6)) { item in
                            NavigationLink {
                                ClothingDetail(item: item, repository: clothing, images: images, ai: ai)
                            } label: {
                                ClothingCard(item: item, images: images).frame(width: 145)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var savedOutfits: some View {
        VStack(alignment: .leading, spacing: 12) {
            HomeSectionHeader(title: "Saved Outfits", actionTitle: "View All", action: showSaved)
            if saved.isEmpty {
                Text("Save an outfit to find it here later.").foregroundStyle(.secondary)
            } else {
                ForEach(saved.prefix(3)) { outfit in
                    NavigationLink {
                        SavedOutfitDetail(outfit: outfit, repository: outfits, images: images)
                    } label: {
                        SavedOutfitRow(outfit: outfit, images: images)
                            .padding(12)
                            .background(.background, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct HomeStatisticTile: View {
    let title: LocalizedStringKey
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(count, format: .number).font(.title2.monospacedDigit())
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.forward")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.background, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(count, format: .number))
    }
}

private struct HomeSectionHeader: View {
    let title: LocalizedStringKey
    let actionTitle: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(actionTitle, action: action).font(.subheadline)
            }
            VStack(alignment: .leading) {
                Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Button(actionTitle, action: action).font(.subheadline)
            }
        }
    }
}
