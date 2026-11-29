import CoreData
import Foundation
import Combine
import SwiftUI

enum SleepState: String { case awake = "Idle", sleeping = "Monitoring", processing = "Processing" }

// MARK: - Smart Sleep Environment Monitor (SRDS state machine: Awake → Sleeping → Processing → Awake)
final class SleepMonitorManager: ObservableObject {
    static let shared = SleepMonitorManager()

    private enum Keys {
        static let enabled = "sleepMonitorEnabled", start = "sleepStartMinutes", end = "sleepEndMinutes"
        static let lastNight = "sleepLastNightKey", checkpoint = "sleepCheckpoint", since = "sleepEnabledSince"
    }
    // Detection tuning
    private let spikeThreshold = 0.04          // g user acceleration
    private let onsetQuietSeconds = 600.0      // 10 min without movement = asleep
    private let burstGap = 60.0                // s between movement seconds that separates two disturbances
    private let awakeWindow = 300              // s; ≥120 moving seconds in this window = awake
    private let minMinutes = 3                 // minimum noise samples to keep a record
    private let testSessionMaxSeconds = 1800.0 // SR-12: test sessions outside the window auto-stop

    // MARK: Settings (user defined — FR-22)
    @Published var enabled: Bool { didSet {
        UserDefaults.standard.set(enabled, forKey: Keys.enabled)
        if enabled { if UserDefaults.standard.object(forKey: Keys.since) == nil { UserDefaults.standard.set(Date(), forKey: Keys.since) } }
        else { UserDefaults.standard.removeObject(forKey: Keys.since) }
        reschedule() } }
    @Published var startMinutes: Int { didSet { UserDefaults.standard.set(startMinutes, forKey: Keys.start); reschedule() } }
    @Published var endMinutes: Int { didSet { UserDefaults.standard.set(endMinutes, forKey: Keys.end); reschedule() } }

    // MARK: Live state
    @Published var state: SleepState = .awake
    @Published var sessionStart: Date?
    @Published var minutesSampled = 0
    @Published var disturbances = 0
    @Published var sleepOnset: Date?
    @Published var movingNow = false
    @Published var message: String?
    @Published var isTestSession = false

    private var noiseLevels: [Double] = []
    private var minuteEnergy: [Double] = []
    private var minuteStart = Date()
    private var peakNoise = 0.0
    private var awakeSeconds = 0.0
    private var timer: Timer?
    private var listenerID: UUID?

    // motion processing (serial queue)
    private let q = DispatchQueue(label: "phas.sleep.motion")
    private var secStart: TimeInterval = 0
    private var secMax = 0.0
    private var recentMoving: [Bool] = []
    private var lastMovingSecond: TimeInterval = -1000
    private var quietSince: TimeInterval = 0
    private var qDisturb = 0
    private var qOnsetT: TimeInterval?
    private var qAwake = 0.0
    private var qClock: TimeInterval = 0
    private var onsetWall: Date?
    private var wallAtFirstSample: Date?

    private init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: Keys.enabled)
        startMinutes = d.object(forKey: Keys.start) as? Int ?? 23 * 60
        endMinutes = d.object(forKey: Keys.end) as? Int ?? 7 * 60
    }

    private var repo: HealthRepository { HealthRepository(context: PersistenceController.shared.container.viewContext) }

    // MARK: Schedule validation
    var scheduleLengthMinutes: Int { ((endMinutes - startMinutes) + 1440) % 1440 }
    var scheduleWarning: String? {
        if startMinutes == endMinutes { return "Bedtime and wake-up time cannot be the same." }
        if scheduleLengthMinutes < 180 { return "The sleep window must be at least 3 hours long." }
        if scheduleLengthMinutes > 14 * 60 { return "The sleep window cannot be longer than 14 hours." }
        return nil
    }
    var scheduleIsValid: Bool { scheduleWarning == nil }

    // MARK: Schedule helpers
    func isInsideWindow(_ date: Date = Date()) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if startMinutes == endMinutes { return false }
        return startMinutes < endMinutes ? (m >= startMinutes && m < endMinutes) : (m >= startMinutes || m < endMinutes)
    }

    private func windowStart(containing date: Date) -> Date? {
        guard isInsideWindow(date) else { return nil }
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let day = cal.startOfDay(for: date)
        let base = m >= startMinutes ? day : cal.date(byAdding: .day, value: -1, to: day)!
        return base.addingTimeInterval(Double(startMinutes) * 60)
    }

    private func nightKey(_ d: Date) -> String { String(Int(d.timeIntervalSince1970)) }

    private func reschedule() {
        if enabled && scheduleIsValid { NotificationManager.shared.scheduleSleepReminder(startMinutes: startMinutes) }
        else { NotificationManager.shared.cancelSleepReminder() }
    }

    // MARK: Lifecycle
    /// Call once when the main UI appears. Resumes an interrupted night and starts the scheduler.
    func start() {
        guard timer == nil else { return }
        reschedule()
        if enabled && UserDefaults.standard.object(forKey: Keys.since) == nil { UserDefaults.standard.set(Date(), forKey: Keys.since) }
        resumeCheckpointIfNeeded()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func tick() {
        let now = Date()
        switch state {
        case .awake:
            if !isInsideWindow(now) { recoverMissedNightIfNeeded(); return }
            guard enabled, scheduleIsValid, let ws = windowStart(containing: now),
                  UserDefaults.standard.string(forKey: Keys.lastNight) != nightKey(ws) else { return }
            begin(test: false)
        case .sleeping:
            guard let s = sessionStart else { return }
            if isTestSession {
                if now.timeIntervalSince(s) > testSessionMaxSeconds && !isInsideWindow(now) { finish() }
            } else if !isInsideWindow(now) {
                finish()                                   // SR-12: mic off automatically at window end
            }
        case .processing: break
        }
    }

    /// Manual start. Inside the window it behaves like a normal night; outside it is a ≤30 min test session.
    func startNow() { begin(test: !isInsideWindow()) }

    func stop() { if state == .sleeping { finish() } }

    // MARK: Begin
    private func begin(test: Bool, restore: Checkpoint? = nil) {
        guard state == .awake else { return }
        EnvironmentMonitor.shared.requestPermission { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                self.message = "Microphone permission denied — sleep monitoring is disabled. Enable it in Settings › PHAS."
                return
            }
            self.message = nil
            self.isTestSession = test
            self.noiseLevels = []; self.minuteEnergy = []; self.minuteStart = Date()
            self.peakNoise = 0; self.minutesSampled = 0; self.disturbances = 0
            self.sleepOnset = nil; self.onsetWall = nil; self.awakeSeconds = 0
            self.sessionStart = Date()
            if let cp = restore {
                self.noiseLevels = cp.levels; self.peakNoise = cp.peak; self.disturbances = cp.disturbances
                self.onsetWall = cp.onset; self.sleepOnset = cp.onset; self.awakeSeconds = cp.awake
                self.sessionStart = cp.start; self.minutesSampled = cp.levels.count
            }
            self.state = .sleeping
            if !test, let ws = self.windowStart(containing: Date()) {
                UserDefaults.standard.set(self.nightKey(ws), forKey: Keys.lastNight)
            }
            self.q.async {
                self.resetMotionState()
                if let cp = restore { self.qDisturb = cp.disturbances; self.qAwake = cp.awake
                    if cp.onset != nil { self.qOnsetT = 0 } }
            }
            MotionManager.shared.setLowPowerMode(true)
            self.listenerID = MotionManager.shared.addListener { [weak self] s in self?.q.async { self?.motion(s) } }
            EnvironmentMonitor.shared.onSample = { [weak self] db in self?.noise(db) }
            EnvironmentMonitor.shared.start()
        }
    }

    // MARK: Noise (main thread, ~2 Hz) → one energy-averaged value per minute
    private func noise(_ db: Double) {
        minuteEnergy.append(pow(10, db / 10))
        peakNoise = max(peakNoise, db)
        if Date().timeIntervalSince(minuteStart) >= 60 { closeMinute() }
    }

    private func closeMinute() {
        guard minuteEnergy.count >= 10 else { minuteStart = Date(); minuteEnergy = []; return }
        let avg = 10 * log10(minuteEnergy.reduce(0, +) / Double(minuteEnergy.count))
        noiseLevels.append(avg)
        minutesSampled = noiseLevels.count
        minuteEnergy = []; minuteStart = Date()
        saveCheckpoint()
    }

    // MARK: Motion (serial queue, 10 Hz)
    private func resetMotionState() {
        secStart = 0; secMax = 0; recentMoving = []; lastMovingSecond = -1000
        quietSince = 0; qDisturb = 0; qOnsetT = nil; qAwake = 0; qClock = 0; wallAtFirstSample = nil
    }

    private func motion(_ s: MotionSample) {
        if wallAtFirstSample == nil { wallAtFirstSample = Date(); secStart = s.t; quietSince = s.t }
        secMax = max(secMax, s.userMagnitude)
        guard s.t - secStart >= 1 else { return }
        let moving = secMax > spikeThreshold
        secStart = s.t; secMax = 0; qClock = s.t

        recentMoving.append(moving)
        if recentMoving.count > awakeWindow { recentMoving.removeFirst() }
        if moving {
            if qOnsetT != nil && s.t - lastMovingSecond > burstGap { qDisturb += 1 }   // SRDS: motion spike → disturbance++
            lastMovingSecond = s.t
            if qOnsetT == nil { quietSince = s.t }
        }
        if qOnsetT == nil && s.t - quietSince >= onsetQuietSeconds {                    // inactivity → Mark Sleep Start
            qOnsetT = quietSince
            let wall = Date().addingTimeInterval(-(s.t - quietSince))
            DispatchQueue.main.async { self.onsetWall = wall; self.sleepOnset = wall }
        }
        let sustained = recentMoving.filter { $0 }.count >= 120
        if qOnsetT != nil && sustained { qAwake += 1 }
        let d = qDisturb, a = qAwake
        DispatchQueue.main.async { self.disturbances = d; self.awakeSeconds = a; self.movingNow = moving }
    }

    // MARK: Finish → Processing → save
    private func finish(end endOverride: Date? = nil, estimate: SleepMotionEstimator.Estimate? = nil) {
        guard state == .sleeping else { return }
        state = .processing
        if minuteEnergy.count >= 10 { closeMinute() }
        EnvironmentMonitor.shared.stop()
        if let id = listenerID { MotionManager.shared.removeListener(id); listenerID = nil }
        MotionManager.shared.setLowPowerMode(false)

        let end = endOverride ?? Date(), start = sessionStart ?? end
        defer {
            clearCheckpoint()
            state = .awake; sessionStart = nil
        }
        let env = SleepScoring.environmentScore(noiseLevels: noiseLevels)
        let haveNoise = noiseLevels.count >= minMinutes && env != nil
        // The app was closed for part of the night: use the iPhone's own motion history for the sleep time
        if let est = estimate { onsetWall = est.onset; awakeSeconds = 0 }
        guard haveNoise || estimate != nil else {
            message = "Session too short (\(noiseLevels.count) min of noise data) — nothing was saved."
            return
        }
        var hours = 0.0, quality: Double? = nil
        if let onset = onsetWall {
            hours = estimate?.hours ?? max(0, (end.timeIntervalSince(onset) - awakeSeconds) / 3600)
            if haveNoise, let e = env { quality = SleepScoring.qualityScore(sleepHours: hours, disturbances: disturbances, envScore: e.score) }
        }
        let result = SleepNightResult(start: start, end: end,
                                      avgNoise: haveNoise ? env!.avg : 0, peakNoise: haveNoise ? peakNoise : 0,
                                      category: env?.category ?? .quiet, envScore: haveNoise ? env!.score : -1,
                                      qualityScore: quality, sleepHours: hours, disturbances: disturbances,
                                      minutesSampled: haveNoise ? noiseLevels.count : 0, isTest: isTestSession)
        repo.saveSleep(result)
        DailyScoreService.shared.refreshFromStore()
        if !isTestSession, haveNoise, let e = env { NotificationManager.shared.sendSleepSummary(score: e.score, category: e.category.rawValue) }
        message = isTestSession ? "Test session saved (not counted in your daily score)."
                : (estimate != nil ? "Night saved. Part of it was estimated from your iPhone's motion history." : "Night saved.")
    }

    // MARK: Missed night (app was not open) — estimate from iPhone motion history
    private func windowEnd(after start: Date) -> Date {
        let cal = Calendar.current
        var d = cal.startOfDay(for: start).addingTimeInterval(Double(endMinutes) * 60)
        if d <= start { d = cal.date(byAdding: .day, value: 1, to: d)! }
        return d
    }

    /// Called from the background coordinator (never starts the microphone).
    func recoverMissedNight() { if state == .awake && !isInsideWindow() { recoverMissedNightIfNeeded() } }

    private func recoverMissedNightIfNeeded() {
        guard enabled, scheduleIsValid, state == .awake,
              let since = UserDefaults.standard.object(forKey: Keys.since) as? Date else { return }
        let cal = Calendar.current, now = Date()
        var end = cal.startOfDay(for: now).addingTimeInterval(Double(endMinutes) * 60)
        if end > now { end = cal.date(byAdding: .day, value: -1, to: end)! }
        let lengthMin = ((endMinutes - startMinutes) + 1440) % 1440
        let start = end.addingTimeInterval(-Double(lengthMin) * 60)
        guard now.timeIntervalSince(start) < 6.5 * 86400,          // iPhone keeps ~7 days of motion history
              start >= since.addingTimeInterval(-3600),            // only nights after the schedule was switched on
              UserDefaults.standard.string(forKey: Keys.lastNight) != nightKey(start) else { return }
        UserDefaults.standard.set(nightKey(start), forKey: Keys.lastNight)   // handle each night only once

        SleepMotionEstimator.estimate(from: start, to: end) { [weak self] est in
            guard let self = self, let est = est, est.hours >= 1 else { return }
            let r = SleepNightResult(start: start, end: end, avgNoise: 0, peakNoise: 0, category: .quiet,
                                     envScore: -1, qualityScore: nil, sleepHours: est.hours, disturbances: 0,
                                     minutesSampled: 0, isTest: false)
            self.repo.saveSleep(r)
            DailyScoreService.shared.refreshFromStore()
            self.message = "PHAS was not running last night, so your sleep time was estimated from the iPhone's motion history (no noise data)."
            NotificationManager.shared.sendSleepEstimate(hours: est.hours)
        }
    }

    // MARK: Checkpoint (survive app kill / relaunch)
    struct Checkpoint: Codable {
        var start: Date; var levels: [Double]; var peak: Double; var disturbances: Int
        var onset: Date?; var awake: Double; var test: Bool
    }

    private func saveCheckpoint() {
        guard let s = sessionStart else { return }
        let cp = Checkpoint(start: s, levels: noiseLevels, peak: peakNoise, disturbances: disturbances,
                            onset: onsetWall, awake: awakeSeconds, test: isTestSession)
        if let data = try? JSONEncoder().encode(cp) { UserDefaults.standard.set(data, forKey: Keys.checkpoint) }
    }
    private func clearCheckpoint() { UserDefaults.standard.removeObject(forKey: Keys.checkpoint) }

    private func resumeCheckpointIfNeeded() {
        guard let data = UserDefaults.standard.data(forKey: Keys.checkpoint),
              let cp = try? JSONDecoder().decode(Checkpoint.self, from: data) else { return }
        guard Date().timeIntervalSince(cp.start) < 16 * 3600 else { clearCheckpoint(); return }
        if !cp.test && isInsideWindow() {
            begin(test: false, restore: cp)          // still night time: continue recording
        } else {
            // window ended while the app was closed: save what was captured
            noiseLevels = cp.levels; peakNoise = cp.peak; disturbances = cp.disturbances
            onsetWall = cp.onset; awakeSeconds = cp.awake; isTestSession = cp.test
            sessionStart = cp.start; state = .sleeping
            let end = cp.test ? Date() : windowEnd(after: cp.start)
            if cp.test { finish(); return }
            SleepMotionEstimator.estimate(from: cp.start, to: end) { [weak self] est in
                self?.finish(end: end, estimate: est)
            }
        }
    }
}
