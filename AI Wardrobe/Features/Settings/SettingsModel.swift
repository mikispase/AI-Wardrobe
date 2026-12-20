import Observation

@Observable
final class SettingsModel {
    private(set) var status: AIAvailability = .unavailable
    private let ai: any ClothingAnalyzing

    init(ai: any ClothingAnalyzing) { self.ai = ai }

    func refreshAvailability() { status = ai.availability }
}
