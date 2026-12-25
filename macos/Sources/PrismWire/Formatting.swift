import Foundation

public enum PrismFormat {
    public static func bytes(_ count: UInt64) -> String {
        if count == 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var val = Double(count)
        var idx = 0
        while val >= 1024.0 && idx < units.count - 1 {
            val /= 1024.0
            idx += 1
        }
        if idx == 0 {
            return "\(Int(val)) B"
        } else if val >= 100 {
            return String(format: "%.0f %@", val, units[idx])
        } else if val >= 10 {
            return String(format: "%.1f %@", val, units[idx])
        } else {
            return String(format: "%.2f %@", val, units[idx])
        }
    }

    public static func speed(_ bytesPerSec: UInt64) -> String {
        guard bytesPerSec > 0 else { return "0 B/s" }
        return "\(bytes(bytesPerSec))/s"
    }

    public static func eta(_ secs: UInt64?) -> String {
        guard let secs, secs > 0 else { return "" }
        if secs < 60 {
            return "\(secs) 秒"
        } else if secs < 3600 {
            let m = secs / 60
            let s = secs % 60
            return s > 0 ? "\(m) 分 \(s) 秒" : "\(m) 分"
        } else if secs < 86400 {
            let h = secs / 3600
            let m = (secs % 3600) / 60
            return "\(h) 小时 \(m) 分"
        } else {
            let d = secs / 86400
            return "> \(d) 天"
        }
    }

    public static func clock(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0, seconds.isFinite else { return "" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%d:%02d", m, s)
        }
    }

    /// Zero-allocation pure-Swift relative timestamp (avoids creating ICU `RelativeDateTimeFormatter` in SwiftUI `body`).
    public static func relativeTimestamp(_ ms: Int64) -> String {
        guard ms > 0 else { return "—" }
        let nowSec = Date().timeIntervalSince1970
        let delta = max(0, Int(nowSec - Double(ms) / 1000.0))
        if delta < 5 {
            return "刚刚"
        } else if delta < 60 {
            return "\(delta) 秒前"
        } else if delta < 3600 {
            return "\(delta / 60) 分钟前"
        } else if delta < 86400 {
            return "\(delta / 3600) 小时前"
        } else if delta < 86400 * 30 {
            return "\(delta / 86400) 天前"
        } else if delta < 86400 * 365 {
            return "\(delta / (86400 * 30)) 个月前"
        } else {
            return "\(delta / (86400 * 365)) 年前"
        }
    }
}
