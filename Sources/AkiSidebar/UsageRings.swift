import AkiCore
import AkiText
import Foundation

/// A limits ring: what it shows in big, and the line under it (the same on every system).
public enum UsageRings {
    /// How much of `metric` is used, in percent (today's share can pass 100).
    public static func value(_ metric: UsageMetric, of limits: UsageLimits, now: Date = Date()) -> Int? {
        switch metric {
        case .week: limits.week?.percent
        case .fiveHour: limits.fiveHour?.percent
        case .month: limits.month?.percent
        case .today: limits.week.flatMap { UsageLimits.pace(of: $0, now: now) }
        case .fiveHourLeft, .weekLeft, .none: nil
        }
    }

    /// What this AI reports, so its menu offers only that (all of them before it reports).
    public static func offered(for limits: UsageLimits) -> [UsageMetric] {
        let found = UsageMetric.allCases.filter { $0 == .none || value($0, of: limits) != nil || line($0, of: limits) != nil }
        return found.count > 1 ? found : UsageMetric.allCases
    }

    /// The share the ring fills: the one chosen, or the first this AI reports
    /// (Codex on some plans has no 5-hour window, on others only a month).
    public static func main(_ chosen: UsageMetric, of limits: UsageLimits) -> UsageMetric {
        if chosen.isShare, value(chosen, of: limits) != nil { return chosen }
        return [UsageMetric.week, .month, .fiveHour].first { value($0, of: limits) != nil } ?? .week
    }

    /// The line under the ring: "5H 13%", "5H 1h47", "WEEK 3d 4h" (nil: just the ring's name).
    public static func line(_ metric: UsageMetric, of limits: UsageLimits, now: Date = Date()) -> (text: String, color: RGBA)? {
        switch metric {
        case .none: return nil
        case .fiveHourLeft, .weekLeft:
            let limit = metric == .fiveHourLeft ? limits.fiveHour : limits.week
            guard let limit, let resets = limit.resets else { return nil }
            return ("\(metric.short) \(left(until: resets, now: now))", SidebarLook.band(limit.percent))
        default:
            return value(metric, of: limits, now: now).map { ("\(metric.short) \($0)%", SidebarLook.band(metric, $0)) }
        }
    }

    /// How long until `date`, short: "47 min", "1h47", "3d 4h".
    public static func left(until date: Date, now: Date = Date()) -> String {
        let minutes = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return "\(minutes / 60)h\(String(format: "%02d", minutes % 60))" }
        return "\(minutes / (24 * 60))d \(minutes % (24 * 60) / 60)h"
    }
}
