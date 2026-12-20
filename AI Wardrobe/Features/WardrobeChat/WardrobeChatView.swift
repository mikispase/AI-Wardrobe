import SwiftUI

struct WardrobeChatView: View {
    let images: any ImageStoring
    @State private var model: WardrobeChatModel
    @State private var draft = ""
    @State private var confirmsClear = false
    @FocusState private var composerFocused: Bool
    @Environment(\.timeZone) private var timeZone
    @Environment(\.scenePhase) private var scenePhase
    @State private var availability = AIAvailability.unavailable

    init(clothing: any ClothingRepository, outfits: any OutfitRepository, images: any ImageStoring, ai: FoundationModelsService) {
        self.images = images
        _model = State(initialValue: WardrobeChatModel(clothing: clothing, outfits: outfits, ai: ai))
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if model.transcript.messages.isEmpty && availability == .available {
                        starters
                    }
                    ForEach(model.transcript.messages) { message in
                        messageRow(message)
                    }
                    if model.isDownloadingLanguage {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView("Downloading translation model…")
                            Text("The first download needs Wi-Fi.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Stop Waiting") { model.cancel() }
                                .buttonStyle(.bordered)
                        }
                    } else if model.isResponding {
                        ChatTypingIndicator()
                    }
                    if let error = model.storageError {
                        Text(error).foregroundStyle(.secondary)
                    }
                    Color.clear.frame(height: 1).id("chat-bottom")
                }
                .frame(maxWidth: 680)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.transcript.messages.count, initial: true) {
                scroll.scrollTo("chat-bottom", anchor: .bottom)
            }
            .onChange(of: model.isResponding) {
                if model.isResponding { scroll.scrollTo("chat-bottom", anchor: .bottom) }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .safeAreaInset(edge: .bottom) { composer }
        .navigationTitle("Wardrobe Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
//            ToolbarItem(placement: .topBarTrailing) {
//                Link(destination: Self.translationTerms) {
//                    Label("About Google Translation", systemImage: "info.circle")
//                }
//            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear Chat", systemImage: "trash") { confirmsClear = true }
                    .disabled(model.transcript.messages.isEmpty)
            }
        }
        .confirmationDialog("Clear this conversation?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Clear Chat", role: .destructive) { model.clear() }
        }
        .task {
            model.load()
            availability = model.availability
        }
        .onAppear { availability = model.availability }
        .onChange(of: scenePhase) {
            if scenePhase == .active { availability = model.availability }
        }
        .onDisappear { model.cancel() }
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 10) {
            starter("What did I wear yesterday?")
            starter("What will the weather be like tomorrow?")
            starter("Give me a work outfit for tomorrow.")
            starter("How many black clothing items do I have?")
        }
        .buttonStyle(.bordered)
    }

    private func starter(_ prompt: LocalizedStringResource) -> some View {
        Button {
            let language = AppLanguage.current
            model.send(language.resolve(prompt), englishInput: AppLanguage.english.resolve(prompt))
            composerFocused = false
        } label: {
            Text(prompt).multilineTextAlignment(.leading)
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if availability != .available {
                Text(availability.message).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 4) {
                TextField("Ask about your wardrobe", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .textFieldStyle(.plain)
                    .padding(.leading, 16)
                    .padding(.vertical, 14)
                    .frame(minHeight: 52, alignment: .leading)
                    .disabled(availability != .available)

                Button {
                    send(draft)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(canSend ? Color(uiColor: .systemBackground) : Color.secondary)
                        .frame(width: 32, height: 32)
                        .background(canSend ? Color.primary : Color.primary.opacity(0.08), in: .circle)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send")
                .disabled(!canSend)
                .padding(.trailing, 4)
                .padding(.bottom, 4)
            }
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        }
        .frame(maxWidth: 680)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool {
        availability == .available && !model.isResponding
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send(_ text: String) {
        availability = model.availability
        guard availability == .available else { return }
        model.send(text)
        draft = ""
        composerFocused = false
    }

    private func messageRow(_ message: WardrobeChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let dayKey = message.dayKey,
               let day = WardrobeChatDates.date(from: dayKey, in: WardrobeChatDates.calendar(in: timeZone)) {
                Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day().year())
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            if let occasion = message.occasion {
                Text(occasion.title).font(.subheadline).foregroundStyle(.secondary)
            }
            if let weather = message.weather {
                let temperature = OutfitWeatherModel.displayTemperature(Measurement(value: weather.celsius, unit: .celsius))
                Label {
                    Text("\(temperature), \(weather.condition)")
                } icon: {
                    Image(systemName: weather.symbol)
                }
                .font(.subheadline)
            }
            Text(verbatim: message.text)
                .textSelection(.enabled)
                .accessibilityLabel(message.fromUser ? AppLanguage.current.resolve("You: \(message.text)") : message.text)
            ForEach(message.cards) { card in
                outfitCard(card)
            }
            if let results = message.searchResults, results.count > 0 {
                if !results.pieces.isEmpty {
                    garmentGrid(results.pieces)
                }
                ForEach(results.outfits) { card in
                    outfitCard(card)
                }
            }
            if let choice = model.transcript.pendingGarmentChoice, choice.messageID == message.id {
                garmentChoices(choice.candidates)
            }
//            if message.translated == true {
//                Image(.googleTranslateAttribution)
//                    .padding(4)
//                    .background(.white, in: .rect(cornerRadius: 4))
//                    .accessibilityLabel("Powered by Google Translate")
//            }
//            if message.retryLanguage != nil {
//                Button("Translate with Google") { model.retryTranslation(message) }
//                    .buttonStyle(.bordered)
//                    .disabled(model.isResponding)
//            }
        }
        .padding(12)
        .background(message.fromUser ? Color(uiColor: .tertiarySystemGroupedBackground) : Color(uiColor: .secondarySystemGroupedBackground),
                    in: .rect(cornerRadius: 16))
        .frame(maxWidth: .infinity, alignment: message.fromUser ? .trailing : .leading)
    }

    private static var translationTerms: URL {
        URL(string: "https://developers.google.com/ml-kit/language/translation/translation-terms")
            ?? URL.applicationDirectory
    }

    private func garmentChoices(_ pieces: [WardrobeChatPiece]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), alignment: .top)]) {
            ForEach(pieces) { piece in
                if let item = model.wardrobe[piece.id] {
                    Button {
                        model.chooseGarment(piece.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            ClothingPhotoView(item: item, images: images, showsOriginalWhenCutoutMissing: true)
                                .frame(height: 80)
                            Text(verbatim: piece.name).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isResponding)
                }
            }
        }
    }

    private func outfitCard(_ card: WardrobeChatCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let dayKey = card.dayKey,
               let day = WardrobeChatDates.date(from: dayKey, in: WardrobeChatDates.calendar(in: timeZone)) {
                Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: card.name)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let explanation = card.explanation {
                Text(verbatim: explanation).font(.subheadline).foregroundStyle(.secondary)
            }
            garmentGrid(card.pieces)
        }
        .padding(10)
        .background(Color(uiColor: .systemGroupedBackground), in: .rect(cornerRadius: 12))
    }

    private func garmentGrid(_ pieces: [WardrobeChatPiece]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), alignment: .top)], alignment: .leading) {
            ForEach(pieces) { piece in
                VStack(alignment: .leading, spacing: 4) {
                    Group {
                        if let item = model.wardrobe[piece.id] {
                            ClothingPhotoView(item: item, images: images, showsOriginalWhenCutoutMissing: true)
                        } else {
                            Image(systemName: "hanger")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(.quaternary, in: .rect(cornerRadius: 12))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(height: 80)
                    Text(verbatim: piece.name).font(.caption)
                    if let days = piece.wearDays {
                        Text("Days worn: \(days)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct ChatTypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "apple.intelligence")
                .font(.callout.weight(.semibold))

            if reduceMotion {
                dots(active: nil)
            } else {
                Color.clear
                    .frame(width: 34, height: 16)
                    .phaseAnimator([0, 1, 2, 3]) { view, phase in
                        view.overlay { dots(active: phase) }
                    } animation: { _ in
                        .easeInOut(duration: 0.24)
                    }
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preparing a reply")
    }

    private func dots(active: Int?) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { index in
                Circle()
                    .frame(width: 6, height: 6)
                    .opacity(active == nil || active == index ? 1 : 0.45)
                    .offset(y: active == index ? -3 : 0)
            }
        }
        .frame(width: 34, height: 16)
    }
}
