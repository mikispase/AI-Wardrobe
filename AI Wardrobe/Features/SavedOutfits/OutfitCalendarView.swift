import SwiftData
import SwiftUI

struct OutfitCalendarView: View {
    let images: any ImageStoring
    let repository: any OutfitRepository

    @Environment(\.calendar) private var calendar
    @Query(sort: \OutfitWear.recordedAt, order: .reverse) private var history: [OutfitWear]
    @Query private var wardrobe: [ClothingItem]
    @Query(sort: \OutfitPlan.createdAt, order: .reverse) private var plans: [OutfitPlan]
    @Query private var outfits: [Outfit]
    @State private var model: OutfitCalendarModel

    init(images: any ImageStoring, repository: any OutfitRepository) {
        self.images = images
        self.repository = repository
        _model = State(initialValue: OutfitCalendarModel(repository: repository))
    }

    var body: some View {
        @Bindable var model = model
        let days = Dictionary(grouping: history, by: \.dayKey)
        let plannedDays = Dictionary(grouping: plans, by: \.dayKey)
        let selectedKey = OutfitWear.dayKey(for: model.selectedDate, timeZone: calendar.timeZone)
        let selected = days[selectedKey] ?? []
        let planned = plannedDays[selectedKey] ?? []
        let isFuture = model.isFuture(model.selectedDate, calendar: calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                monthPicker
                OutfitCalendarGrid(model: model, days: days, plannedDays: plannedDays)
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
                    if !planned.isEmpty {
                        PlannedOutfitsSection(
                            plans: planned, outfits: outfits, wardrobe: wardrobe, images: images,
                            model: model, isFuture: isFuture
                        )
                    }
                    if selected.isEmpty && planned.isEmpty {
                        Text(isFuture ? "No outfits planned for this day." : "No outfits logged for this day.")
                            .foregroundStyle(.secondary)
                    } else if !selected.isEmpty {
                        if !planned.isEmpty {
                            Text("Worn").font(.headline).accessibilityAddTraits(.isHeader)
                        }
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
            WearEntryPicker(day: day, timeZone: calendar.timeZone, repository: repository, images: images)
        }
        .sheet(item: $model.editingPlan) { plan in
            let items = plan.preview(outfits: outfits, wardrobe: wardrobe)?.items ?? []
            OutfitPlanEditor(
                images: images,
                model: OutfitPlanEditorModel(
                    plan: plan, date: model.selectedDate, calendar: calendar, items: items, repository: repository
                ),
                onSaved: model.showDate
            )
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
        let date = model.selectedDate
        return Group {
            if calendar.isDateInToday(date) {
                Menu("Add Outfit", systemImage: "plus") {
                    CalendarOutfitActions(date: date, model: model)
                }
            } else {
                CalendarOutfitActions(date: date, model: model)
            }
        }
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
        }
        .buttonStyle(.plain)
    }
}

private struct OutfitCalendarGrid: View {
    let model: OutfitCalendarModel
    let days: [Int: [OutfitWear]]
    let plannedDays: [Int: [OutfitPlan]]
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
                    OutfitCalendarDay(
                        date: date, count: days[key]?.count ?? 0,
                        plannedCount: plannedDays[key]?.count ?? 0, model: model
                    )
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
    let plannedCount: Int
    let model: OutfitCalendarModel
    @Environment(\.calendar) private var calendar

    var body: some View {
        let isSelected = calendar.isDate(model.selectedDate, inSameDayAs: date)
        let isToday = calendar.isDateInToday(date)
        let markerColor = isSelected ? Color(uiColor: .systemBackground) : Color.accentColor
        Button {
            model.selectedDate = date
        } label: {
            VStack(spacing: 3) {
                Text(date, format: .dateTime.day())
                    .font(isToday ? .body.bold() : .body)
                HStack(spacing: 3) {
                    Circle().fill(count > 0 ? markerColor : .clear)
                        .frame(width: 5, height: 5)
                    RoundedRectangle(cornerRadius: 1)
                        .strokeBorder(plannedCount > 0 ? markerColor : .clear, lineWidth: 1)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : .primary)
            .background(isSelected ? Color.primary : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            CalendarOutfitActions(date: date, model: model)
        }
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityValue(Text("Outfits worn: \(count), planned: \(plannedCount)"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CalendarOutfitActions: View {
    let date: Date
    let model: OutfitCalendarModel

    @Environment(\.calendar) private var calendar

    var body: some View {
        let isToday = calendar.isDateInToday(date)
        let isFuture = model.isFuture(date, calendar: calendar)
        if isToday || isFuture {
            Button("Plan Outfit", systemImage: "calendar.badge.plus") {
                model.addOutfit(on: date, isPlanning: true)
            }
        }
        if !isFuture {
            Button(isToday ? "Log as Worn" : "Add Outfit", systemImage: "plus") {
                model.addOutfit(on: date, isPlanning: false)
            }
        }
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
    @Query private var plans: [OutfitPlan]
    @State private var model: WearEntryModel

    init(day: WearDaySelection, timeZone: TimeZone, repository: any OutfitRepository, images: any ImageStoring) {
        self.timeZone = timeZone
        self.images = images
        _model = State(initialValue: WearEntryModel(date: day.date, repository: repository, isPlanning: day.isPlanning))
        let dayKey = OutfitWear.dayKey(for: day.date, timeZone: timeZone)
        _logged = Query(filter: #Predicate<OutfitWear> { $0.dayKey == dayKey })
        _plans = Query(filter: #Predicate<OutfitPlan> { $0.dayKey == dayKey })
    }

    var body: some View {
        let choices = model.selectableOutfits(outfits, history: logged, plans: plans)
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        WornClothingPicker(
                            images: images, confirmationTitle: model.isPlanning ? "Add to Plan" : "Add to Calendar"
                        ) { selectedIDs in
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
                            outfits.isEmpty ? "No Saved Outfits" : (model.isPlanning ? "All Outfits Already Planned" : "All Outfits Already Logged"),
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
            .navigationTitle(model.isPlanning ? "Plan Outfit" : "Add Outfit")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
