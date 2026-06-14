import Foundation

struct Channel: Codable, Equatable {
    let id: String
    var title: String
    var subscriberCount: Int
    var viewCount: Int
    var videoCount: Int
    var uploadsPlaylistId: String
}

struct Video: Equatable {
    let id: String
    let title: String
    let publishedAt: Date
    let viewCount: Int
    let likeCount: Int
    let commentCount: Int
    let durationSeconds: Int

    // YouTube treats vertical videos up to 3 minutes as Shorts
    var isShort: Bool { durationSeconds > 0 && durationSeconds <= 180 }

    static func parseDuration(_ iso: String) -> Int {
        var seconds = 0
        var digits = ""
        for ch in iso {
            if ch.isNumber {
                digits.append(ch)
            } else {
                let value = Int(digits) ?? 0
                digits = ""
                switch ch {
                case "D": seconds += value * 86_400
                case "H": seconds += value * 3_600
                case "M": seconds += value * 60
                case "S": seconds += value
                default: break
                }
            }
        }
        return seconds
    }
}

/// A point-in-time capture of a channel's stats, used to compute differences
/// across refreshes and over rolling 1/3/7-day windows.
struct StatSnapshot: Codable {
    let date: Date
    let subscriberCount: Int
    let viewCount: Int
    let videoCount: Int
}

/// A video's stats captured at the previous refresh, used to show per-refresh deltas.
struct VideoStat: Codable {
    let viewCount: Int
    let likeCount: Int
    let commentCount: Int
}

enum VideoSort: String, CaseIterable {
    case date = "Date"
    case views = "Views"
    case likes = "Likes"
    case comments = "Comments"
}
