import Foundation

/// Lightweight persistence backed by UserDefaults.
final class Store {
    static let shared = Store()

    private let defaults = UserDefaults.standard
    private let channelsKey = "channels"
    private let apiKeyKey = "apiKey"
    private let sortKey = "videoSort"
    private let lastRefreshKey = "lastRefresh"

    var channels: [Channel] {
        get {
            guard let data = defaults.data(forKey: channelsKey),
                  let list = try? JSONDecoder().decode([Channel].self, from: data)
            else { return [] }
            return list
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: channelsKey)
            }
        }
    }

    var apiKey: String {
        get { defaults.string(forKey: apiKeyKey) ?? "" }
        set { defaults.set(newValue, forKey: apiKeyKey) }
    }

    var videoSort: VideoSort {
        get { VideoSort(rawValue: defaults.string(forKey: sortKey) ?? "") ?? .date }
        set { defaults.set(newValue.rawValue, forKey: sortKey) }
    }

    var lastRefresh: Date? {
        get { defaults.object(forKey: lastRefreshKey) as? Date }
        set { defaults.set(newValue, forKey: lastRefreshKey) }
    }
}
