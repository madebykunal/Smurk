import Foundation

// Plain-language numbers and times shown in the UI.

nonisolated func formatDuration(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

nonisolated func formatTimeLeft(_ seconds: Int?) -> String? {
    guard let seconds, seconds >= 0 else { return nil }
    switch seconds {
    case ..<10: return "a few seconds left"
    case ..<60: return "under a minute left"
    case ..<3600: return "about \(Int((Double(seconds) / 60).rounded())) min left"
    default: return "about \(seconds / 3600) hr \((seconds % 3600) / 60) min left"
    }
}

nonisolated func formatLastChecked(_ date: Date?) -> String {
    guard let date else { return "Not checked yet" }
    let minutes = Int(Date.now.timeIntervalSince(date) / 60)
    switch minutes {
    case ..<2: return "Checked just now"
    case ..<60: return "Checked \(minutes) min ago"
    case ..<(24 * 60): return "Checked \(minutes / 60) hr ago"
    default: return "Checked \(minutes / (24 * 60)) days ago"
    }
}
