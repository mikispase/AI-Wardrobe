import CoreLocation
import Foundation
import Security

struct CurrentOutfitWeather {
    let locality: String
    let temperature: Measurement<UnitTemperature>
    let apparentTemperature: Measurement<UnitTemperature>
    let condition: String
    let symbolName: String
    let observedAt: Date
    let season: Season

    var suggestion: Weather {
        Weather(apparentCelsius: apparentTemperature.converted(to: .celsius).value)
    }
}

protocol CurrentWeatherProviding {
    func currentWeather() async throws -> CurrentOutfitWeather
}

enum CurrentWeatherError: LocalizedError {
    case notConfigured
    case invalidKey
    case keyStorage
    case quotaExceeded
    case locationPermission
    case locationUnavailable
    case weatherUnavailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            String(localized: "Add your OpenWeather key to use current weather.")
        case .invalidKey:
            String(localized: "OpenWeather rejected this key. Check it or enter a new key.")
        case .keyStorage:
            String(localized: "The weather key couldn’t be accessed in Keychain.")
        case .quotaExceeded:
            String(localized: "The OpenWeather usage limit was reached. Choose the weather manually for now.")
        case .locationPermission:
            String(localized: "Allow location access in Settings to use local weather, or choose the weather manually.")
        case .locationUnavailable:
            String(localized: "Your location couldn’t be found. Try again or choose the weather manually.")
        case .weatherUnavailable:
            String(localized: "Current weather is unavailable. Try again or choose the weather manually.")
        }
    }
}

struct OpenWeatherKeyStore {
    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "AI Wardrobe",
            kSecAttrAccount as String: "OpenWeather"
        ]
    }

    func read() throws -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8) else { throw CurrentWeatherError.keyStorage }
        return key
    }

    func save(_ value: String) throws {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw CurrentWeatherError.notConfigured }
        let attributes = [kSecValueData as String: Data(key.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw CurrentWeatherError.keyStorage }
        var item = query.merging(attributes) { _, new in new }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CurrentWeatherError.keyStorage }
    }

    func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CurrentWeatherError.keyStorage }
    }
}

struct OpenWeatherService: CurrentWeatherProviding {
    let keys: OpenWeatherKeyStore

    init(keys: OpenWeatherKeyStore = OpenWeatherKeyStore()) {
        self.keys = keys
    }

    func currentWeather() async throws -> CurrentOutfitWeather {
        guard let key = try keys.read() else { throw CurrentWeatherError.notConfigured }
        let position = try await requestLocation()
        try Task.checkCancellation()

        let latitude = (position.coordinate.latitude * 100).rounded() / 100
        let longitude = (position.coordinate.longitude * 100).rounded() / 100
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.openweathermap.org"
        components.path = "/data/2.5/weather"
        components.queryItems = [
            URLQueryItem(name: "appid", value: key),
            URLQueryItem(name: "lat", value: String(latitude)),
            URLQueryItem(name: "lon", value: String(longitude)),
            URLQueryItem(name: "units", value: "metric")
        ]
        guard let url = components.url else { throw CurrentWeatherError.weatherUnavailable }

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let response: (Data, URLResponse)
        do {
            response = try await session.data(for: URLRequest(url: url, timeoutInterval: 15))
        } catch {
            try Task.checkCancellation()
            throw CurrentWeatherError.weatherUnavailable
        }
        guard let http = response.1 as? HTTPURLResponse else { throw CurrentWeatherError.weatherUnavailable }
        return try OpenWeatherResponse.decodeWeather(response.0, statusCode: http.statusCode, latitude: latitude)
    }

    private func requestLocation() async throws -> CLLocation {
        try await withThrowingTaskGroup(of: CLLocation.self) { group in
            group.addTask { try await Self.firstLocation() }
            group.addTask {
                try await Task.sleep(for: .seconds(45))
                throw CurrentWeatherError.locationUnavailable
            }
            defer { group.cancelAll() }
            guard let location = try await group.next() else { throw CurrentWeatherError.locationUnavailable }
            return location
        }
    }

    private nonisolated static func firstLocation() async throws -> CLLocation {
        for try await update in CLLocationUpdate.liveUpdates() {
            try Task.checkCancellation()
            if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                throw CurrentWeatherError.locationPermission
            }
            if let location = update.location, location.horizontalAccuracy >= 0 { return location }
        }
        throw CurrentWeatherError.locationUnavailable
    }
}

struct OpenWeatherResponse: Decodable {
    struct Temperatures: Decodable {
        let temp: Double
        let feelsLike: Double
    }

    struct Condition: Decodable {
        let id: Int
        let description: String
        let icon: String

        var symbolName: String {
            switch id {
            case 200..<300: "cloud.bolt.rain"
            case 300..<600: "cloud.rain"
            case 600..<700: "cloud.snow"
            case 700..<800: "cloud.fog"
            case 800: icon.hasSuffix("n") ? "moon.stars" : "sun.max"
            case 801: icon.hasSuffix("n") ? "cloud.moon" : "cloud.sun"
            default: "cloud"
            }
        }
    }

    let name: String?
    let main: Temperatures
    let weather: [Condition]
    let dt: TimeInterval
    let timezone: Int

    static func decodeWeather(_ data: Data, statusCode: Int, latitude: Double) throws -> CurrentOutfitWeather {
        switch statusCode {
        case 200..<300: break
        case 401, 403: throw CurrentWeatherError.invalidKey
        case 429: throw CurrentWeatherError.quotaExceeded
        default: throw CurrentWeatherError.weatherUnavailable
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Self.self, from: data),
              let condition = response.weather.first else { throw CurrentWeatherError.weatherUnavailable }
        let observedAt = Date(timeIntervalSince1970: response.dt)
        return CurrentOutfitWeather(
            locality: response.name ?? "",
            temperature: Measurement(value: response.main.temp, unit: .celsius),
            apparentTemperature: Measurement(value: response.main.feelsLike, unit: .celsius),
            condition: condition.description,
            symbolName: condition.symbolName,
            observedAt: observedAt,
            season: Season.localSeason(on: observedAt, latitude: latitude, utcOffset: response.timezone)
        )
    }
}
