import SwiftData
import SwiftUI

struct OutfitCalendarView: View {
    let images: any ImageStoring
    let repository: any OutfitRepository

    @Environment(\.calendar) private var calendar
    @Query(sort: \OutfitWear.recordedAt, order: .reverse) private var history: [OutfitWear]
    @Query private var wardrobe: [ClothingItem]
    @State private var model: OutfitCalendarModel

    init(images: any ImageStoring, repository: any OutfitRepository) {
        self.images = images
        self.repository = repository
        _model = State(initialValue: OutfitCalendarModel(repository: repository))
    }

    var body: some View {
        @Bindable var model = model
        let days = Dictionary(grouping: history, by: \.dayKey)
        let selected = days[OutfitWear.dayKey(for: model.selectedDate, timeZone: calendar.timeZone)] ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                monthPicker
                OutfitCalendarGrid(model: model, days: days)
                VStack(alignment: .leading, spacing: 12) {
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            selectedDayHeading
                            Spacer()
                            addOutfitButton
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            selectedDayHeading
                            addOutfitButton
                        }
                    }
                    if selected.isEmpty {
                        Text("No outfits logged for this day.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(selected) { entry in
                            OutfitWearCard(entry: entry, wardrobe: wardrobe, images: images) {
                                model.editingEntry = entry
                            } onDelete: {
                                model.deletingEntry = entry
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 640)
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Calendar")
        .toolbar {
            Button("Today", action: model.selectToday)
                .disabled(calendar.isDateInToday(model.selectedDate))
        }
        .sheet(item: $model.addingDay) { day in
            WearEntryPicker(date: day.date, timeZone: calendar.timeZone, repository: repository, images: images)
        }
        .sheet(item: $model.editingEntry) { entry in
            WearEntryEditor(entry: entry, date: model.selectedDate, repository: repository) { date in
                model.showDate(date)
            }
        }
        .confirmationDialog("Delete Calendar Entry?", isPresented: Binding(
            get: { model.deletingEntry != nil },
            set: { if !$0 { model.deletingEntry = nil } }
        ), titleVisibility: .visible, presenting: model.deletingEntry) { entry in
            Button("Delete Entry", role: .destructive) {
                model.delete(entry)
            }
        } message: { entry in
            Text("Remove “\(entry.outfitName)” from this day?")
        }
        .alert("Calendar Error", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private var selectedDayHeading: some View {
        Text(model.selectedDate, format: .dateTime.weekday(.wide).month(.wide).day())
            .font(.title2.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private var addOutfitButton: some View {
        Button("Add Outfit", systemImage: "plus") { model.addOutfit(on: model.selectedDate, calendar: calendar) }
            .buttonStyle(.bordered)
    }

    private var monthPicker: some View {
        HStack {
            Button("Previous Month", systemImage: "chevron.backward") { model.changeMonth(by: -1, calendar: calendar) }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            Spacer(minLength: 8)
            Text(model.monthStart(in: calendar), format: .dateTime.month(.wide).year())
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button("Next Month", systemImage: "chevron.forward") { model.changeMonth(by: 1, calendar: calendar) }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(calendar.isDate(model.displayedMonth, equalTo: .now, toGranularity: .month))
        }
        .buttonStyle(.plain)
    }
}

private struct OutfitCalendarGrid: View {
    let model: OutfitCalendarModel
    let days: [Int: [OutfitWear]]
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        let cells = model.monthCells(in: calendar)
        let weekdays = model.weekdays(in: calendar, locale: locale)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 5) {
            ForEach(weekdays.indices, id: \.self) { index in
                Text(weekdays[index])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            ForEach(cells.indices, id: \.self) { index in
                if let date = cells[index] {
                    let key = OutfitWear.dayKey(for: date, timeZone: calendar.timeZone)
                    OutfitCalendarDay(date: date, count: days[key]?.count ?? 0, model: model)
                } else {
                    Color.clear.frame(height: 44).accessibilityHidden(true)
                }
            }
        }
        .padding(8)
        .background(.background, in: .rect(cornerRadius: 18))
    }
}

private struct OutfitCalendarDay: View {
    let date: Date
    let count: Int
    let model: OutfitCalendarModel
    @Environment(\.calendar) private var calendar

    var body: some View {
        let isSelected = calendar.isDate(model.selectedDate, inSameDayAs: date)
        let isToday = calendar.isDateInToday(date)
        Button {
            model.selectedDate = date
        } label: {
            VStack(spacing: 3) {
                Text(date, format: .dateTime.day())
                    .font(isToday ? .body.bold() : .body)
                Circle()
                    .fill(count > 0 ? (isSelected ? Color(uiColor: .systemBackground) : Color.accentColor) : .clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : .primary)
            .background(isSelected ? Color.primary : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(date > .now)
        .contextMenu {
            if date <= .now {
                Button("Add Outfit", systemImage: "plus") { model.addOutfit(on: date, calendar: calendar) }
            }
        }
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue(count == 0 ? Text("No outfits logged") : Text("Outfits logged: \(count)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct OutfitWearCard: View {
    let entry: OutfitWear
    let wardrobe: [ClothingItem]
    let images: any ImageStoring
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let ids = Set(entry.clothingIDs)
        let available = wardrobe.filter { ids.contains($0.id) }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(entry.outfitName).font(.headline)
                Spacer()
                Menu {
                    Button("Edit Entry", systemImage: "pencil", action: onEdit)
                    Button("Delete Entry", systemImage: "trash", role: .destructive, action: onDelete)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Options for \(entry.outfitName)")
            }
            if !available.isEmpty { OutfitCollage(items: available, images: images) }
            if available.count < ids.count {
                Text(ListFormatter.localizedString(byJoining: entry.clothingNames))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: .rect(cornerRadius: 18))
    }
}

private struct WearEntryEditor: View {
    let entry: OutfitWear
    let onSaved: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Query(sort: \Outfit.createdAt, order: .reverse) private var outfits: [Outfit]
    @State private var model: WearEntryModel

    init(entry: OutfitWear, date: Date, repository: any OutfitRepository, onSaved: @escaping (Date) -> Void) {
        self.entry = entry
        self.onSaved = onSaved
        _model = State(initialValue: WearEntryModel(date: date, repository: repository))
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                DatePicker("Date Worn", selection: $model.date, in: ...Date(), displayedComponents: .date)
                Picker("Outfit", selection: $model.replacementID) {
                    Text("Keep \(entry.outfitName)").tag(UUID?.none)
                    ForEach(outfits.filter { $0.id != entry.outfitID }) { outfit in
                        Text(outfit.name).tag(Optional(outfit.id))
                    }
                }
                if let errorMessage = model.errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit Calendar Entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.update(entry, timeZone: calendar.timeZone) {
                            onSaved(model.date)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

private struct WearEntryPicker: View {
    let timeZone: TimeZone
    let images: any ImageStoring

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Outfit.createdAt, order: .reverse) private var outfits: [Outfit]
    @Query private var logged: [OutfitWear]
    @State private var model: WearEntryModel

    init(date: Date, timeZone: TimeZone, repository: any OutfitRepository, images: any ImageStoring) {
        self.timeZone = timeZone
        self.images = images
        _model = State(initialValue: WearEntryModel(date: date, repository: repository))
        let dayKey = OutfitWear.dayKey(for: date, timeZone: timeZone)
        _logged = Query(filter: #Predicate<OutfitWear> { $0.dayKey == dayKey })
    }

    var body: some View {
        let choices = model.unloggedOutfits(outfits, history: logged)
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        WornClothingPicker(images: images) { selectedIDs in
                            try model.addClothing(selectedIDs, timeZone: timeZone)
                            dismiss()
                        }
                    } label: {
                        Label("Choose Clothing Photos", systemImage: "photo.on.rectangle")
                    }
                } header: {
                    Text(model.date, format: .dateTime.weekday(.wide).month(.wide).day().year())
                }
                Section("Saved Outfits") {
                    if choices.isEmpty {
                        ContentUnavailableView(
                            outfits.isEmpty ? "No Saved Outfits" : "All Outfits Already Logged",
                            systemImage: "calendar"
                        )
                    } else {
                        ForEach(choices) { outfit in
                            Button {
                                if model.addOutfit(outfit, timeZone: timeZone) { dismiss() }
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(outfit.name).font(.headline)
                                    OutfitCollage(items: outfit.clothingItems, images: images)
                                }
                                .padding(.vertical, 6)
                                .accessibilityElement(children: .combine)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let errorMessage = model.errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
            }
            .navigationTitle("Add Outfit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
