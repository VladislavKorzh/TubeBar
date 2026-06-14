import Foundation

/// Lightweight persistence backed by UserDefaults.
final class Store {
    static let shared = Store()

    private let defaults = UserDefaults.standard
    private let channelsKey = "channels"
    private let apiKeyKey = "apiKey"
    private let sortKey = "videoSort"
    private let lastRefreshKey = "lastRefresh"
    private let statHistoryKey = "statHistory"
    private let previousVideoStatsKey = "previousVideoStats"
    private let autoRefreshKey = "autoRefreshEnabled"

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

    /// Channel id -> snapshots, ordered oldest to newest.
    var statHistory: [String: [StatSnapshot]] {
        get {
            guard let data = defaults.data(forKey: statHistoryKey),
                  let map = try? JSONDecoder().decode([String: [StatSnapshot]].self, from: data)
            else { return [:] }
            return map
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: statHistoryKey)
            }
        }
    }

    /// Video id -> stats at the previous refresh. Replaced wholesale each refresh,
    /// so it stays bounded to the videos browsed in the last cycle.
    var previousVideoStats: [String: VideoStat] {
        get {
            guard let data = defaults.data(forKey: previousVideoStatsKey),
                  let map = try? JSONDecoder().decode([String: VideoStat].self, from: data)
            else { return [:] }
            return map
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: previousVideoStatsKey)
            }
        }
    }

    /// Defaults to true when unset (a missing value means "on").
    var autoRefreshEnabled: Bool {
        get { defaults.object(forKey: autoRefreshKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: autoRefreshKey) }
    }
}
