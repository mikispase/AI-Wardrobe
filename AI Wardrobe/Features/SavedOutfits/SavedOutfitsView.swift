import SwiftData
import SwiftUI

enum OutfitsRoute: Hashable {
    case saved
}

struct OutfitsHub: View {
    let outfits: any OutfitRepository
    let images: any ImageStoring
    let present: (OutfitSheet) -> Void
    @Query(sort: \Outfit.createdAt, order: .reverse) private var saved: [Outfit]

    var body: some View {
        List {
            Section {
                Button("Generate Outfit", systemImage: "sparkles") { present(.generator) }
                Button("Create Outfit", systemImage: "plus") { present(.manual) }
                Button("Calendar", systemImage: "calendar") { present(.calendar) }
            }
            Section("Saved Outfits") {
                if saved.isEmpty {
                    ContentUnavailableView("No Saved Outfits", systemImage: "bookmark", description: Text("Save an outfit to wear it again."))
                } else {
                    NavigationLink(value: OutfitsRoute.saved) { Label("All Saved Outfits", systemImage: "bookmark") }
                    ForEach(saved.prefix(3)) { outfit in
                        NavigationLink {
                            SavedOutfitDetail(outfit: outfit, repository: outfits, images: images)
                        } label: {
                            SavedOutfitRow(outfit: outfit, images: images)
                        }
                    }
                }
            }
        }
        .navigationTitle("Outfits")
        .navigationDestination(for: OutfitsRoute.self) { route in
            switch route {
            case .saved:
                SavedOutfitsView(repository: outfits, images: images)
            }
        }
    }
}

struct SavedOutfitsView: View {
    let repository: any OutfitRepository
    let images: any ImageStoring
    @Query(sort: \Outfit.createdAt, order: .reverse) private var outfits: [Outfit]
    @Query private var wearHistory: [OutfitWear]
    @Environment(\.scenePhase) private var scenePhase
    @State private var favoritesOnly = false
    @State private var model: SavedOutfitsModel

    init(repository: any OutfitRepository, images: any ImageStoring) {
        self.repository = repository
        self.images = images
        _model = State(initialValue: SavedOutfitsModel(repository: repository))
    }

    private var visible: [Outfit] { favoritesOnly ? outfits.filter(\.isFavorite) : outfits }

    var body: some View {
        let wornOutfits = model.wornIDs(in: wearHistory)
        List {
            Toggle("Favorites Only", isOn: $favoritesOnly)
            if visible.isEmpty {
                ContentUnavailableView(
                    favoritesOnly ? "No Favorite Outfits" : "No Saved Outfits",
                    systemImage: favoritesOnly ? "heart" : "bookmark"
                )
            }
            ForEach(visible) { outfit in
                HStack(spacing: 4) {
                    NavigationLink {
                        SavedOutfitDetail(outfit: outfit, repository: repository, images: images)
                    } label: {
                        SavedOutfitRow(outfit: outfit, images: images)
                    }

                    let isWorn = wornOutfits.contains(outfit.id)
                    Button {
                        model.toggleWornToday(for: outfit, history: wearHistory)
                    } label: {
                        Image(systemName: isWorn ? "checkmark.circle.fill" : "calendar.badge.plus")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(isWorn ? "Undo Wore Today for \(outfit.name)" : "Wore Today: \(outfit.name)")
                }
            }
        }
        .navigationTitle("Saved Outfits")
        .onAppear { model.refreshToday() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshToday() }
        }
        .alert("Outfit Error", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct SavedOutfitRow: View {
    let outfit: Outfit
    let images: any ImageStoring

    var body: some View {
        HStack(spacing: 12) {
            if let item = outfit.clothingItems.sorted(by: { $0.createdAt < $1.createdAt }).first {
                ClothingPhotoView(item: item, images: images)
                    .frame(width: 60, height: 60)
            } else {
                Image(systemName: "hanger").frame(width: 60, height: 60)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(outfit.name).font(.headline)
                Text(outfit.occasion.title).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if outfit.isFavorite {
                Image(systemName: "heart.fill").accessibilityLabel("Favorite")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SavedOutfitDetail: View {
    let outfit: Outfit
    let repository: any OutfitRepository
    let images: any ImageStoring
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var showingEditor = false
    @State private var model: SavedOutfitsModel
    @Query private var wearHistory: [OutfitWear]
    @Environment(\.scenePhase) private var scenePhase

    init(outfit: Outfit, repository: any OutfitRepository, images: any ImageStoring) {
        self.outfit = outfit
        self.repository = repository
        self.images = images
        _model = State(initialValue: SavedOutfitsModel(repository: repository))
        let id = outfit.id
        _wearHistory = Query(filter: #Predicate<OutfitWear> { $0.outfitID == id })
    }

    var body: some View {
        let wornToday = model.wornIDs(in: wearHistory).contains(outfit.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                OutfitCollage(items: outfit.clothingItems, images: images)
                LabeledContent("Occasion") { Text(outfit.occasion.title) }
                if !OutfitRules.complete(outfit.clothingItems.compactMap { $0.category.outfitSlot }) {
                    Label("This outfit is missing clothing.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                }
                if !outfit.outfitDescription.isEmpty { Text(outfit.outfitDescription) }
                if wornToday {
                    Label("Worn Today", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                    Button("Undo Wore Today", action: { model.toggleWornToday(for: outfit, history: wearHistory) })
                } else {
                    Button("Wore Today", systemImage: "calendar.badge.plus", action: { model.toggleWornToday(for: outfit, history: wearHistory) })
                        .buttonStyle(.borderedProminent)
                }
                Button("Delete Outfit", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
            .padding()
        }
        .navigationTitle(outfit.name)
        .onAppear { model.refreshToday() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshToday() }
        }
        .sheet(isPresented: $showingEditor) {
            NavigationStack {
                ManualOutfitView(repository: repository, images: images, editing: outfit)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { showingEditor = false }
                        }
                    }
            }
        }
        .toolbar {
            Button {
                showingEditor = true
            } label: {
                Label("Edit Outfit", systemImage: "pencil")
            }
            Button(outfit.isFavorite ? "Remove from Favorites" : "Favorite", systemImage: outfit.isFavorite ? "heart.fill" : "heart") {
                model.toggleFavorite(outfit)
            }
        }
        .confirmationDialog("Delete this saved outfit?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Outfit", role: .destructive) {
                if model.delete(outfit) { dismiss() }
            }
        }
        .alert("Outfit Error", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }
}
