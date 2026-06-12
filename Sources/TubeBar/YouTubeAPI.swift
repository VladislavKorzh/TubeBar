import Foundation

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum ChannelRef {
    case id(String)
    case handle(String)
    case username(String)
    case freeform(String)
}

struct VideoPage {
    let videos: [Video]
    let nextPageToken: String?
}

/// Minimal YouTube Data API v3 client. Quota costs:
/// channels.list = 1, playlistItems.list = 1, videos.list = 1, search.list = 100.
final class YouTubeAPI {
    static let shared = YouTubeAPI()

    private let base = "https://www.googleapis.com/youtube/v3"

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: - Public

    /// Accepts "@handle", "youtube.com/..." URLs, "UC..." IDs, or a free-text name.
    func resolveChannel(_ input: String) async throws -> Channel {
        switch Self.parse(input) {
        case .id(let id):
            return try await firstChannel(["id": id], notFound: "No channel found for ID “\(id)”.")
        case .handle(let handle):
            return try await firstChannel(["forHandle": handle], notFound: "No channel found for handle “@\(handle)”.")
        case .username(let user):
            return try await firstChannel(["forUsername": user], notFound: "No channel found for username “\(user)”.")
        case .freeform(let query):
            if let channel = try? await firstChannel(["forHandle": query], notFound: "") {
                return channel
            }
            let id = try await searchChannelId(query)
            return try await firstChannel(["id": id], notFound: "No channel found for “\(query)”.")
        }
    }

    /// Refreshes stats for all channels in one request per 50 IDs.
    func fetchChannels(ids: [String]) async throws -> [Channel] {
        var result: [Channel] = []
        var start = 0
        while start < ids.count {
            let chunk = Array(ids[start..<min(start + 50, ids.count)])
            start += 50
            let data = try await get("/channels", [
                "part": "snippet,statistics,contentDetails",
                "id": chunk.joined(separator: ","),
                "maxResults": "50",
            ])
            let response = try decoder.decode(ChannelListResponse.self, from: data)
            result += (response.items ?? []).map(Channel.init(api:))
        }
        return result
    }

    /// One page (20) of a channel's uploads, newest first.
    func fetchVideos(playlistId: String, pageToken: String?) async throws -> VideoPage {
        var query = ["part": "contentDetails", "playlistId": playlistId, "maxResults": "20"]
        if let pageToken { query["pageToken"] = pageToken }
        let data = try await get("/playlistItems", query)
        let page = try decoder.decode(PlaylistItemsResponse.self, from: data)

        let ids = (page.items ?? []).compactMap { $0.contentDetails?.videoId }
        guard !ids.isEmpty else { return VideoPage(videos: [], nextPageToken: nil) }

        let videoData = try await get("/videos", [
            "part": "snippet,statistics,contentDetails",
            "id": ids.joined(separator: ","),
            "maxResults": "50",
        ])
        let videoResponse = try decoder.decode(VideoListResponse.self, from: videoData)
        var byId: [String: Video] = [:]
        for item in videoResponse.items ?? [] {
            byId[item.id] = Video(api: item)
        }
        // keep the playlist's upload order
        return VideoPage(videos: ids.compactMap { byId[$0] }, nextPageToken: page.nextPageToken)
    }

    // MARK: - Input parsing

    static func parse(_ raw: String) -> ChannelRef {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.contains("youtube.com") || s.contains("youtu.be") {
            if let id = component(after: "/channel/", in: s) { return .id(id) }
            if let user = component(after: "/user/", in: s) { return .username(user) }
            if let handle = component(after: "/@", in: s) { return .handle(handle) }
            if let custom = component(after: "/c/", in: s) { return .freeform(custom) }
        }
        if s.hasPrefix("@") { return .handle(String(s.dropFirst())) }
        if s.hasPrefix("UC"), s.count == 24, !s.contains(" ") { return .id(s) }
        return .freeform(s)
    }

    private static func component(after marker: String, in s: String) -> String? {
        guard let range = s.range(of: marker) else { return nil }
        let token = s[range.upperBound...].prefix { !"/?&#".contains($0) }
        return token.isEmpty ? nil : String(token)
    }

    // MARK: - Requests

    private func firstChannel(_ params: [String: String], notFound: String) async throws -> Channel {
        var query = params
        query["part"] = "snippet,statistics,contentDetails"
        let data = try await get("/channels", query)
        let response = try decoder.decode(ChannelListResponse.self, from: data)
        guard let item = response.items?.first else {
            throw APIError(message: notFound.isEmpty ? "Channel not found." : notFound)
        }
        return Channel(api: item)
    }

    private func searchChannelId(_ query: String) async throws -> String {
        let data = try await get("/search", [
            "part": "snippet", "type": "channel", "q": query, "maxResults": "1",
        ])
        let response = try decoder.decode(SearchListResponse.self, from: data)
        guard let id = response.items?.first?.id?.channelId else {
            throw APIError(message: "No channel found for “\(query)”.")
        }
        return id
    }

    private func get(_ path: String, _ query: [String: String]) async throws -> Data {
        let key = Store.shared.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw APIError(message: "No API key set. Choose “Set API Key…” from the menu first.")
        }
        var components = URLComponents(string: base + path)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "key", value: key)]
        guard let url = components.url else { throw APIError(message: "Bad request URL.") }

        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if let envelope = try? JSONDecoder().decode(GoogleErrorEnvelope.self, from: data) {
                throw APIError(message: envelope.error.message)
            }
            throw APIError(message: "Request failed (HTTP \(status)).")
        }
        return data
    }
}

// MARK: - Response DTOs (counts arrive as strings)

private struct GoogleErrorEnvelope: Decodable {
    struct Inner: Decodable { let message: String }
    let error: Inner
}

private struct ChannelListResponse: Decodable { let items: [YTChannel]? }

private struct YTChannel: Decodable {
    struct Snippet: Decodable { let title: String }
    struct Statistics: Decodable {
        let viewCount: String?
        let subscriberCount: String?
        let videoCount: String?
    }
    struct ContentDetails: Decodable {
        struct RelatedPlaylists: Decodable { let uploads: String? }
        let relatedPlaylists: RelatedPlaylists?
    }
    let id: String
    let snippet: Snippet
    let statistics: Statistics?
    let contentDetails: ContentDetails?
}

private struct SearchListResponse: Decodable {
    struct Item: Decodable {
        struct Id: Decodable { let channelId: String? }
        let id: Id?
    }
    let items: [Item]?
}

private struct PlaylistItemsResponse: Decodable {
    struct Item: Decodable {
        struct ContentDetails: Decodable { let videoId: String? }
        let contentDetails: ContentDetails?
    }
    let nextPageToken: String?
    let items: [Item]?
}

private struct VideoListResponse: Decodable { let items: [YTVideo]? }

private struct YTVideo: Decodable {
    struct Snippet: Decodable {
        let title: String
        let publishedAt: Date
    }
    struct Statistics: Decodable {
        let viewCount: String?
        let likeCount: String?
        let commentCount: String?
    }
    struct ContentDetails: Decodable { let duration: String? }
    let id: String
    let snippet: Snippet?
    let statistics: Statistics?
    let contentDetails: ContentDetails?
}

private extension Channel {
    init(api: YTChannel) {
        self.init(
            id: api.id,
            title: api.snippet.title,
            subscriberCount: Int(api.statistics?.subscriberCount ?? "") ?? 0,
            viewCount: Int(api.statistics?.viewCount ?? "") ?? 0,
            videoCount: Int(api.statistics?.videoCount ?? "") ?? 0,
            uploadsPlaylistId: api.contentDetails?.relatedPlaylists?.uploads ?? ""
        )
    }
}

private extension Video {
    init(api: YTVideo) {
        self.init(
            id: api.id,
            title: api.snippet?.title ?? "Untitled",
            publishedAt: api.snippet?.publishedAt ?? .distantPast,
            viewCount: Int(api.statistics?.viewCount ?? "") ?? 0,
            likeCount: Int(api.statistics?.likeCount ?? "") ?? 0,
            commentCount: Int(api.statistics?.commentCount ?? "") ?? 0,
            durationSeconds: Video.parseDuration(api.contentDetails?.duration ?? "")
        )
    }
}
