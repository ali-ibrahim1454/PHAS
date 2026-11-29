import Foundation
import CoreData
import Combine
import SwiftUI

/// Builds the rolling 14-day dataset from REAL stored data (HealthKit history + app CoreData sessions)
/// and runs PatternDetectionEngine. Results are persisted as DetectedPattern (FR-27…FR-29).
final class PatternDetectionService: ObservableObject {
    static let shared = PatternDetectionService()

    @Published var patterns: [PatternResult] = []
    @Published var days: [DailyMetrics] = []
    @Published var daysWithData = 0
    @Published var insufficient = true
    @Published var isAnalyzing = false
    @Published var rangeStart: Date?
    @Published var rangeEnd: Date?
    @Published var lastUpdated: Date? = UserDefaults.standard.object(forKey: "patternsLastRun") as? Date

    private let engine = PatternDetectionEngine()
    private var repo: HealthRepository { HealthRepository(context: PersistenceController.shared.container.viewContext) }

    /// FR-29: at least weekly refresh, run at launch.
    func autoRefreshIfNeeded(notify: Bool = false) {
        if let last = lastUpdated, Date().timeIntervalSince(last) < 7 * 86400 { return }
        refresh(notify: notify)
    }

    /// Analyses the 14 completed days before today (today is partial and would bias "low activity").
    func refresh(notify: Bool = false) {
        guard !isAnalyzing else { return }
        isAnalyzing = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let first = cal.date(byAdding: .day, value: -14, to: today)!
        let last = cal.date(byAdding: .day, value: -1, to: today)!

        HealthKitManager.shared.fetchDailyHistory(days: 15) { [weak self] hk in
            DispatchQueue.main.async {      // CoreData viewContext must be used on the main thread
                guard let self = self else { return }
                let sessions = self.repo.fetchRecentSessions(days: 15)
                var bySessionDay: [Date: HealthSession] = [:]
                sessions.forEach { bySessionDay[cal.startOfDay(for: $0.date)] = $0 }
                let goal = Double(HealthKitManager.shared.stepGoal)

                var out: [DailyMetrics] = []
                for offset in 0..<14 {
                    let day = cal.date(byAdding: .day, value: offset, to: first)!
                    let s = bySessionDay[day]
                    let h = hk[day]
                    let steps = h?.steps ?? Double(s?.steps ?? 0)
                    let minutes = h?.activeMinutes ?? Double(s?.activeMinutes ?? 0)
                    // a day is active if either the exercise-minute goal (30) or the step goal is reached
                    let act = max(min(minutes / 30, 1), min(steps / max(goal, 1), 1)) * 100
                    func opt(_ v: Double?) -> Double? { (v ?? -1) >= 0 ? v : nil }
                    out.append(DailyMetrics(
                        date: day, steps: steps, activeMinutes: minutes, activityScore: act,
                        composite: opt(s?.healthScore), gaitScore: opt(s?.gaitScore),
                        sleepEnvScore: opt(s?.sleepEnvScore), balanceScore: opt(s?.balanceScore),
                        hasData: steps > 0 || minutes > 0 || (s?.gaitScore ?? -1) >= 0 || (s?.sleepEnvScore ?? -1) >= 0))
                }
                let result = self.engine.analyze(out)
                self.repo.replaceDetectedPatterns(result.patterns, rangeStart: first, rangeEnd: last)
                let now = Date()
                UserDefaults.standard.set(now, forKey: "patternsLastRun")
                self.days = out; self.patterns = result.patterns
                self.daysWithData = result.daysWithData; self.insufficient = result.insufficient
                self.rangeStart = first; self.rangeEnd = last
                self.lastUpdated = now; self.isAnalyzing = false
                if notify, let p = result.patterns.first(where: { $0.trend == .declining }) ?? result.patterns.first {
                    NotificationManager.shared.sendPattern(p.label)
                }
            }
        }
    }
}
