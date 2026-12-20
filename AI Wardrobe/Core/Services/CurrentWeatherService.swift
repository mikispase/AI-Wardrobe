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
            AppLanguage.current.resolve("Add your OpenWeather key to use current weather.")
        case .invalidKey:
            AppLanguage.current.resolve("OpenWeather rejected this key. Check it or enter a new key.")
        case .keyStorage:
            AppLanguage.current.resolve("The weather key couldn’t be accessed in Keychain.")
        case .quotaExceeded:
            AppLanguage.current.resolve("The OpenWeather usage limit was reached. Choose the weather manually for now.")
        case .locationPermission:
            AppLanguage.current.resolve("Allow location access in Settings to use local weather, or choose the weather manually.")
        case .locationUnavailable:
            AppLanguage.current.resolve("Your location couldn’t be found. Try again or choose the weather manually.")
        case .weatherUnavailable:
            AppLanguage.current.resolve("Current weather is unavailable. Try again or choose the weather manually.")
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
        let (data, status, latitude) = try await load(path: "/data/2.5/weather", key: key)
        return try OpenWeatherResponse.decodeWeather(data, statusCode: status, latitude: latitude)
    }

    func forecast(on date: Date, timeZone: TimeZone) async throws -> CurrentOutfitWeather {
        guard let key = try keys.read() else { throw CurrentWeatherError.notConfigured }
        let (data, status, latitude) = try await load(path: "/data/2.5/forecast", key: key)
        try OpenWeatherResponse.checkStatus(status)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let forecast = try decoder.decode(OpenWeatherForecast.self, from: data)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: forecast.city.timezone) ?? timeZone
        var requestedDay = Calendar(identifier: .gregorian)
        requestedDay.timeZone = timeZone
        let components = requestedDay.dateComponents([.year, .month, .day], from: date)
        guard let localDate = calendar.date(from: components),
              let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: localDate),
              let entry = forecast.list.filter({
                  calendar.isDate(Date(timeIntervalSince1970: $0.dt), inSameDayAs: noon)
              }).min(by: {
                  abs($0.dt - noon.timeIntervalSince1970) < abs($1.dt - noon.timeIntervalSince1970)
              }) else { throw CurrentWeatherError.weatherUnavailable }
        return try OpenWeatherResponse(
            name: forecast.city.name, main: entry.main, weather: entry.weather,
            dt: entry.dt, timezone: forecast.city.timezone
        ).outfitWeather(latitude: latitude)
    }

    private func load(path: String, key: String) async throws -> (Data, Int, Double) {
        let position = try await requestLocation()
        try Task.checkCancellation()

        let latitude = (position.coordinate.latitude * 100).rounded() / 100
        let longitude = (position.coordinate.longitude * 100).rounded() / 100
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.openweathermap.org"
        components.path = path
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
        return (response.0, http.statusCode, latitude)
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

private struct OpenWeatherForecast: Decodable {
    struct City: Decodable {
        let name: String
        let timezone: Int
    }

    struct Entry: Decodable {
        let dt: TimeInterval
        let main: OpenWeatherResponse.Temperatures
        let weather: [OpenWeatherResponse.Condition]
    }

    let city: City
    let list: [Entry]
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

        var localizedDescription: String {
            let language = AppLanguage.selected
            guard language != .english else { return description }
            let label: LocalizedStringResource = switch id {
            case 200..<300: "Thunderstorm"
            case 300..<400: "Drizzle"
            case 500..<600: "Rain"
            case 600..<700: "Snow"
            case 700..<800: "Reduced visibility"
            case 800: "Clear skies"
            case 801...804: "Cloudy"
            default: "Current conditions"
            }
            return language.resolve(label)
        }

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
        try checkStatus(statusCode)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let response = try? decoder.decode(Self.self, from: data) else {
            throw CurrentWeatherError.weatherUnavailable
        }
        return try response.outfitWeather(latitude: latitude)
    }

    static func checkStatus(_ statusCode: Int) throws {
        switch statusCode {
        case 200..<300: break
        case 401, 403: throw CurrentWeatherError.invalidKey
        case 429: throw CurrentWeatherError.quotaExceeded
        default: throw CurrentWeatherError.weatherUnavailable
        }
    }

    func outfitWeather(latitude: Double) throws -> CurrentOutfitWeather {
        guard let condition = weather.first else { throw CurrentWeatherError.weatherUnavailable }
        let observedAt = Date(timeIntervalSince1970: dt)
        return CurrentOutfitWeather(
            locality: name ?? "",
            temperature: Measurement(value: main.temp, unit: .celsius),
            apparentTemperature: Measurement(value: main.feelsLike, unit: .celsius),
            condition: condition.localizedDescription,
            symbolName: condition.symbolName,
            observedAt: observedAt,
            season: Season.localSeason(on: observedAt, latitude: latitude, utcOffset: timezone)
        )
    }
}
