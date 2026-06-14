import Foundation

/// 1234 -> "1.2K", 56_700_000 -> "56.7M"
func compactCount(_ n: Int) -> String {
    let units: [(Double, String)] = [(1e9, "B"), (1e6, "M"), (1e3, "K")]
    for (divisor, suffix) in units where Double(n) >= divisor {
        let scaled = Double(n) / divisor
        if scaled >= 100 {
            return String(format: "%.0f", scaled) + suffix
        }
        return String(format: "%.1f", scaled)
            .replacingOccurrences(of: ".0", with: "") + suffix
    }
    return String(n)
}

/// Signed compact form for deltas: 3400 -> "+3.4K", -1_200_000 -> "−1.2M", 0 -> "±0"
func signedCompact(_ n: Int) -> String {
    if n == 0 { return "±0" }
    return (n > 0 ? "+" : "−") + compactCount(abs(n))
}

func timeAgo(_ date: Date) -> String {
    let s = max(0, Int(Date().timeIntervalSince(date)))
    if s < 3_600 { return "\(max(1, s / 60))m ago" }
    if s < 86_400 { return "\(s / 3_600)h ago" }
    if s < 86_400 * 30 { return "\(s / 86_400)d ago" }
    if s < 86_400 * 365 { return "\(s / (86_400 * 30))mo ago" }
    return "\(s / (86_400 * 365))y ago"
}

func truncate(_ s: String, _ limit: Int) -> String {
    guard s.count > limit else { return s }
    return String(s.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
}
