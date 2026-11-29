import CoreData
import Foundation
import CoreMotion
import Combine

/// Automatic gait & balance monitoring that does not need the app to be open.
///
/// How it works (and what iOS allows):
///  1. CMSensorRecorder makes the iPhone record the accelerometer at 50 Hz for up to 12 hours,
///     even when PHAS is closed. PHAS re-arms it every time it runs.
///  2. Whenever PHAS gets CPU time (app opened, foreground timer, iOS background refresh) it asks
///     the motion chip when you were WALKING, reads the recorded accelerometer data of those walks,
///     analyses them and stores the sessions.
///  3. Problem found → alert notification. Everything normal → one "all normal" notification a day.
/// iOS decides when a closed app may wake up, so notifications can arrive with a delay.
/// Without the gyroscope in the background, sway is not measured: balance is an ESTIMATE from step steadiness.
final class BackgroundGaitService: ObservableObject {
    static let shared = BackgroundGaitService()

    @Published var recorderAvailable = CMSensorRecorder.isAccelerometerRecordingAvailable()
    @Published var lastAnalysis: Date? = UserDefaults.standard.object(forKey: "bgGaitLastRun") as? Date
    @Published var isAnalyzing = false
    @Published var lastResultText = ""

    private let recorder: CMSensorRecorder? = CMSensorRecorder()
    private let activityManager = CMMotionActivityManager()
    private let armKey = "bgGaitLastArm", endKey = "bgGaitLastEnd"

    private var enabled: Bool { UserDefaults.standard.object(forKey: "gaitAutoCapture") as? Bool ?? true }

    // MARK: Lifecycle (the background task and the 10-minute timer live in BackgroundCoordinator)
    func start() {
        guard enabled else { return }
        recorderAvailable = CMSensorRecorder.isAccelerometerRecordingAvailable()
        armRecorder()
    }

    func stop() { }     // analysePending() checks the toggle itself

    /// The recorder keeps going for at most 12 h, so it is re-armed whenever PHAS runs.
    func armRecorder() {
        guard recorderAvailable, let r = recorder else { return }
        let last = UserDefaults.standard.object(forKey: armKey) as? Date ?? .distantPast
        if Date().timeIntervalSince(last) > 6 * 3600 {
            r.recordAccelerometer(forDuration: 12 * 3600)
            UserDefaults.standard.set(Date(), forKey: armKey)
        }
    }

    // MARK: Analysis of everything recorded since the last run
    func analyzePending(maxSeconds: TimeInterval = 40, completion: (() -> Void)? = nil) {
        DispatchQueue.main.async {
            guard self.enabled, self.recorderAvailable, !self.isAnalyzing else { completion?(); return }
            self.armRecorder()
            let end = Date().addingTimeInterval(-30)
            let lastEnd = UserDefaults.standard.object(forKey: self.endKey) as? Date ?? end.addingTimeInterval(-12 * 3600)
            let start = max(lastEnd, end.addingTimeInterval(-48 * 3600))
            guard end.timeIntervalSince(start) > 120 else { completion?(); return }
            self.isAnalyzing = true

            self.fetchWalkingBouts(from: start, to: end) { bouts in
                DispatchQueue.global(qos: .utility).async {
                    var results: [(Date, GaitMetrics)] = []
                    var processedUntil = end
                    let deadline = Date().addingTimeInterval(maxSeconds)
                    for bout in bouts.prefix(15) {
                        if Date() > deadline { processedUntil = bout.0; break }
                        if case .success(let m) = GaitAnalysisEngine.analyzeRecorded(self.readRecorded(bout.0, bout.1)) {
                            results.append((bout.0, m))
                        }
                    }
                    DispatchQueue.main.async {
                        self.persist(results)
                        UserDefaults.standard.set(processedUntil, forKey: self.endKey)
                        UserDefaults.standard.set(Date(), forKey: "bgGaitLastRun")
                        self.lastAnalysis = Date()
                        self.isAnalyzing = false
                        completion?()
                    }
                }
            }
        }
    }

    /// Walking periods (≥ 40 s) from the motion chip's activity history.
    private func fetchWalkingBouts(from: Date, to: Date, completion: @escaping ([(Date, Date)]) -> Void) {
        guard CMMotionActivityManager.isActivityAvailable() else { completion([]); return }
        activityManager.queryActivityStarting(from: from, to: to, to: .main) { acts, _ in
            guard let acts = acts else { completion([]); return }
            var bouts: [(Date, Date)] = []
            for (i, a) in acts.enumerated() where a.walking && a.confidence != .low {
                let segEnd = i + 1 < acts.count ? acts[i + 1].startDate : to
                let s = max(a.startDate, from), e = min(segEnd, to)
                guard e > s else { continue }
                if let l = bouts.last, s.timeIntervalSince(l.1) < 8 { bouts[bouts.count - 1].1 = e } else { bouts.append((s, e)) }
            }
            // skip the first 5 s (warm-up), analyse at most 2 minutes of each walk
            let kept = bouts.filter { $0.1.timeIntervalSince($0.0) >= 40 }
                .map { ($0.0.addingTimeInterval(5), min($0.1, $0.0.addingTimeInterval(125))) }
            completion(kept)
        }
    }

    private func readRecorded(_ s: Date, _ e: Date) -> [(t: TimeInterval, x: Double, y: Double, z: Double)] {
        guard let r = recorder, let list = r.accelerometerData(from: s, to: e) else { return [] }
        var out: [(t: TimeInterval, x: Double, y: Double, z: Double)] = []
        // CMSensorDataList is an Objective-C fast-enumeration object, not a Swift Sequence
        var iterator = NSFastEnumerationIterator(list)
        while let item = iterator.next() {
            if let d = item as? CMRecordedAccelerometerData {
                out.append((d.startDate.timeIntervalSince1970, d.acceleration.x, d.acceleration.y, d.acceleration.z))
            }
        }
        return out
    }

    // MARK: Store + notify (main thread)
    private func persist(_ results: [(Date, GaitMetrics)]) {
        let repo = HealthRepository(context: PersistenceController.shared.container.viewContext)
        var saved: [GaitMetrics] = []
        for (date, m) in results where !repo.hasManualSession(near: date) {
            repo.saveGait(type: "auto", metrics: m, date: date)
            saved.append(m)
        }
        guard !saved.isEmpty else { return }
        DailyScoreService.shared.refreshFromStore()
        GaitBalanceManager.shared.refreshToday()

        let mean = saved.map { $0.gaitScore }.reduce(0, +) / Double(saved.count)
        lastResultText = String(format: "%d walk(s) analysed · average gait score %.0f", saved.count, mean)
        if saved.count >= 2 && mean < GaitConfig.anomalyScore {
            NotificationManager.shared.sendGaitAnomaly(
                title: "Gait irregularity detected",
                detail: String(format: "Your automatic walking checks scored %.0f/100 on average over %d walks.", mean, saved.count))
        } else if mean >= 60 {
            NotificationManager.shared.sendGaitNormal(score: mean, walks: saved.count)
        }
    }
}
