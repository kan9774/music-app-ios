import Foundation

extension Double {
    var formattedDuration: String {
        guard isFinite, self >= 0 else { return "--:--" }
        let totalSeconds = Int(rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

extension Date {
    var formattedLastSync: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_UY")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: self)
    }
}
