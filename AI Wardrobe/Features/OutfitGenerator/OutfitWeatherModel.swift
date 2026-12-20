import Foundation
import Observation

@Observable
final class OutfitWeatherModel {
    let keys: OpenWeatherKeyStore
    private let service: any CurrentWeatherProviding
    private var task: Task<Void, Never>?

    private(set) var snapshot: CurrentOutfitWeather?
    private(set) var message: String?
    private(set) var hasKey = false
    var isLoading: Bool { task != nil }

    init(service: any CurrentWeatherProviding, keys: OpenWeatherKeyStore = OpenWeatherKeyStore()) {
        self.service = service
        self.keys = keys
    }

    func refreshKey() {
        hasKey = (try? keys.read()) != nil
        if !hasKey { snapshot = nil }
        message = nil
    }

    func load(onWeather: @escaping (CurrentOutfitWeather) -> Void) {
        guard task == nil else { return }
        snapshot = nil
        message = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { task = nil } }
            do {
                let value = try await service.currentWeather()
                try Task.checkCancellation()
                snapshot = value
                onWeather(value)
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    static func displayTemperature(_ temperature: Measurement<UnitTemperature>) -> String {
        let rounded = temperature.converted(to: .celsius).value.rounded()
        return Measurement(value: rounded == 0 ? 0 : rounded, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(AppLanguage.current.locale))
    }
}

@Observable
final class OpenWeatherKeyModel {
    var key = ""
    private(set) var message: String?
    private let store: OpenWeatherKeyStore

    var canSave: Bool { !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    init(store: OpenWeatherKeyStore) { self.store = store }

    func save() -> Bool {
        apply { try store.save(key) }
    }

    func remove() -> Bool {
        apply { try store.remove() }
    }

    private func apply(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
