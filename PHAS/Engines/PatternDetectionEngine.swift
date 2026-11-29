import Foundation

// MARK: - Input / Output types
struct DailyMetrics: Identifiable {
    let date: Date
    var steps: Double
    var activeMinutes: Double
    var activityScore: Double       // 0-100
    var composite: Double?          // stored daily health score, nil if the app was not used that day
    var gaitScore: Double?
    var sleepEnvScore: Double?
    var balanceScore: Double?
    var hasData: Bool
    var id: Date { date }
}

enum PatternType: String { case lowActivityDay, improvingTrend, decliningTrend, poorSleepEnvironment, gaitDecline, consistentActiveDay }
enum TrendDirection: String { case improving = "Improving", declining = "Declining", stable = "Stable"
    var icon: String { switch self { case .improving: return "arrow.up.right"; case .declining: return "arrow.down.right"; case .stable: return "arrow.right" } }
}

struct PatternResult: Identifiable {
    let id = UUID()
    let type: PatternType
    let label: String
    let detail: String
    let trend: TrendDirection
    let evidence: Int
}

// MARK: - Extensible rule protocol (SRDS non-functional requirement)
protocol PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult]
}

enum PatternThresholds {
    static let lowActivity = 40.0
    static let highActivity = 80.0
    static let trend = 5.0
    static let decline = 8.0
    static let poorSleep = 40.0
    static let poorSleepNights = 4
    static let minDaysWithData = 7
}

private func average(_ x: [Double]) -> Double { x.isEmpty ? 0 : x.reduce(0, +) / Double(x.count) }

/// SRDS helper IS_DECLINING_TREND
func isDecliningTrend(_ v: [Double]) -> Bool {
    guard v.count >= 4 else { return false }
    let half = v.count / 2
    return average(Array(v.prefix(half))) - average(Array(v.suffix(half))) > PatternThresholds.decline
}

// Pattern 1: consistently low activity on a weekday
struct LowActivityDayRule: PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult] {
        var byDay: [Int: [Double]] = [:]
        for d in days where d.hasData { byDay[calendar.component(.weekday, from: d.date), default: []].append(d.activityScore) }
        return byDay.keys.sorted().compactMap { wd in
            let s = byDay[wd]!
            guard s.count >= 2, average(s) < PatternThresholds.lowActivity else { return nil }
            let name = calendar.weekdaySymbols[wd - 1]
            return PatternResult(type: .lowActivityDay, label: "You are consistently less active on \(name)s",
                                 detail: "Average activity score \(Int(average(s)))/100 across \(s.count) \(name)s.",
                                 trend: .declining, evidence: s.count)
        }
    }
}

// Pattern 2: 7-day vs previous-7-day composite score
struct ScoreTrendRule: PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult] {
        let scored = days.filter { $0.composite != nil }.sorted { $0.date < $1.date }
        let recentDays = Array(scored.suffix(7))
        let previousDays = Array(scored.dropLast(recentDays.count).suffix(7))
        guard recentDays.count >= 3, previousDays.count >= 3 else { return [] }
        let r = average(recentDays.compactMap { $0.composite }), p = average(previousDays.compactMap { $0.composite })
        let detail = String(format: "Recent average %.0f vs previous %.0f.", r, p)
        if r > p + PatternThresholds.trend {
            return [PatternResult(type: .improvingTrend, label: "Your overall health score has improved over the last 7 days", detail: detail, trend: .improving, evidence: recentDays.count + previousDays.count)]
        } else if r < p - PatternThresholds.trend {
            return [PatternResult(type: .decliningTrend, label: "Your overall health score has declined over the last 7 days", detail: detail, trend: .declining, evidence: recentDays.count + previousDays.count)]
        }
        return []
    }
}

// Pattern 3: poor sleep environment
struct PoorSleepEnvironmentRule: PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult] {
        let week = days.sorted { $0.date < $1.date }.suffix(7).compactMap { $0.sleepEnvScore }
        let poor = week.filter { $0 < PatternThresholds.poorSleep }.count
        guard poor >= PatternThresholds.poorSleepNights else { return [] }
        return [PatternResult(type: .poorSleepEnvironment, label: "Your sleep environment has been consistently noisy this week",
                              detail: "\(poor) of the last \(week.count) recorded nights scored below \(Int(PatternThresholds.poorSleep)).",
                              trend: .declining, evidence: poor)]
    }
}

// Pattern 4: gait score decline
struct GaitDeclineRule: PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult] {
        let g = days.sorted { $0.date < $1.date }.compactMap { $0.gaitScore }
        guard isDecliningTrend(g) else { return [] }
        return [PatternResult(type: .gaitDecline, label: "Your gait quality score has been declining. Consider consulting a professional.",
                              detail: String(format: "Earlier average %.0f → recent average %.0f.", average(Array(g.prefix(g.count / 2))), average(Array(g.suffix(g.count / 2)))),
                              trend: .declining, evidence: g.count)]
    }
}

// Extra rule demonstrating extensibility: a reliably active weekday
struct ConsistentActiveDayRule: PatternRule {
    func detect(_ days: [DailyMetrics], calendar: Calendar) -> [PatternResult] {
        var byDay: [Int: [Double]] = [:]
        for d in days where d.hasData { byDay[calendar.component(.weekday, from: d.date), default: []].append(d.activityScore) }
        return byDay.keys.sorted().compactMap { wd in
            let s = byDay[wd]!
            guard s.count >= 2, average(s) >= PatternThresholds.highActivity else { return nil }
            let name = calendar.weekdaySymbols[wd - 1]
            return PatternResult(type: .consistentActiveDay, label: "You are consistently active on \(name)s",
                                 detail: "Average activity score \(Int(average(s)))/100 across \(s.count) \(name)s.",
                                 trend: .improving, evidence: s.count)
        }
    }
}

// MARK: - Engine
struct PatternDetectionEngine {
    var rules: [PatternRule] = [LowActivityDayRule(), ScoreTrendRule(), PoorSleepEnvironmentRule(),
                                GaitDeclineRule(), ConsistentActiveDayRule()]

    struct Output { var patterns: [PatternResult]; var daysWithData: Int; var insufficient: Bool }

    func analyze(_ days: [DailyMetrics], calendar: Calendar = .current) -> Output {
        let n = days.filter { $0.hasData }.count
        guard n >= PatternThresholds.minDaysWithData else {
            return Output(patterns: [], daysWithData: n, insufficient: true)   // SRDS alternate flow
        }
        return Output(patterns: rules.flatMap { $0.detect(days, calendar: calendar) }, daysWithData: n, insufficient: false)
    }
}
