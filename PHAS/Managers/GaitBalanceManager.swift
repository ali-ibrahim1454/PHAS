import CoreData
import Foundation
import Combine
import SwiftUI

// MARK: - Gait & Balance Manager
/// Collects real 50 Hz Core Motion data (accelerometer + gyroscope), runs GaitAnalysisEngine,
/// stores results per session (FR-20) and raises anomaly alerts (FR-21 / FR-41).
final class GaitBalanceManager: ObservableObject {
    static let shared = GaitBalanceManager()

    enum Mode: Equatable { case idle, countdown(Int), walking, balance }

    // Published UI state
    @Published var mode: Mode = .idle
    @Published var elapsed: Double = 0
    @Published var liveSteps = 0
    @Published var liveCadence: Double = 0
    @Published var liveSway: Double = 0
    @Published var errorMessage: String?
    @Published var lastGait: GaitMetrics?
    @Published var lastBalance: BalanceMetrics?
    @Published var today = TodayGaitAggregate()
    @Published var autoCapture: Bool {
        didSet {
            UserDefaults.standard.set(autoCapture, forKey: "gaitAutoCapture")
            if autoCapture { BackgroundGaitService.shared.start() } else { BackgroundGaitService.shared.stop() }
        }
    }

    @Published var placement: GaitPlacement {
        didSet {
            UserDefaults.standard.set(placement.rawValue, forKey: "gaitPlacement")
            q.async { self.placementQ = self.placement }
        }
    }
    private var placementQ: GaitPlacement = .handChest

    static let balanceTestSeconds = 30.0
    static let maxWalkSeconds = 120.0

    // q-confined state
    private let q = DispatchQueue(label: "phas.gait", qos: .userInitiated)
    private var modeQ: Mode = .idle
    private var walkBuffer: [MotionSample] = []
    private var balanceBuffer: [MotionSample] = []
    private var autoBuffer: [MotionSample] = []
    private var lastLiveUpdate: TimeInterval = 0
    private var lastAutoSave = Date.distantPast
    private var listenerID: UUID?
    private var countdownTimer: Timer?
    private var autoStopping = false

    private init() {
        autoCapture = UserDefaults.standard.object(forKey: "gaitAutoCapture") as? Bool ?? true   // automatic monitoring is ON by default
        let saved = GaitPlacement(rawValue: UserDefaults.standard.string(forKey: "gaitPlacement") ?? "") ?? .handChest
        placement = saved
        placementQ = saved
    }

    private var repo: HealthRepository { HealthRepository(context: PersistenceController.shared.container.viewContext) }

    // MARK: Lifecycle
    func startPassiveMonitoring() {
        guard listenerID == nil else { return }
        listenerID = MotionManager.shared.addListener { [weak self] s in
            guard let self = self else { return }
            self.q.async { self.ingest(s) }
        }
        refreshToday()
    }

    func refreshToday() {
        DispatchQueue.main.async { self.today = self.repo.todayGaitAggregate() }
    }

    // MARK: Walking session
    func startWalkSession() {
        guard mode == .idle else { return }
        errorMessage = nil; lastGait = nil
        elapsed = 0; liveSteps = 0; liveCadence = 0; liveSway = 0
        setMode(.walking, reset: true)
    }

    func stopWalkSession() {
        guard mode == .walking else { return }
        q.async {
            let samples = self.walkBuffer
            self.modeQ = .idle; self.walkBuffer = []
            let result = GaitAnalysisEngine.analyzeWalking(samples, placement: self.placementQ)
            DispatchQueue.main.async {
                self.mode = .idle
                switch result {
                case .success(let m): self.complete(walk: m, type: "walk")
                case .failure(let e): self.errorMessage = e.errorDescription
                }
            }
        }
    }

    // MARK: Balance test (stand still 30 s)
    func startBalanceTest() {
        guard mode == .idle else { return }
        errorMessage = nil; lastBalance = nil; elapsed = 0; liveSway = 0
        var remaining = 5
        mode = .countdown(remaining)
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            remaining -= 1
            if remaining <= 0 { t.invalidate(); self.setMode(.balance, reset: true) }
            else { self.mode = .countdown(remaining) }
        }
    }

    func cancel() {
        countdownTimer?.invalidate()
        q.async { self.modeQ = .idle; self.walkBuffer = []; self.balanceBuffer = [] }
        DispatchQueue.main.async { self.mode = .idle; self.elapsed = 0 }
    }

    private func setMode(_ m: Mode, reset: Bool) {
        mode = m
        q.async {
            self.modeQ = m
            if reset { self.walkBuffer = []; self.balanceBuffer = []; self.lastLiveUpdate = 0; self.autoStopping = false }
        }
    }

    // MARK: Sample ingestion (runs on q at 50 Hz)
    private func ingest(_ s: MotionSample) {
        switch modeQ {
        case .walking:
            walkBuffer.append(s)
            guard let first = walkBuffer.first else { return }
            let el = s.t - first.t
            if s.t - lastLiveUpdate > 0.5 {
                lastLiveUpdate = s.t
                let window = walkBuffer.filter { s.t - $0.t <= 10 }
                var cad = 0.0
                if case .success(let m) = GaitAnalysisEngine.analyzeWalking(window, placement: placementQ) { cad = m.cadence }
                let steps = estimateSteps(walkBuffer)
                let sway = window.suffix(100).map { $0.horizontalGyro }.reduce(0, +) / Double(max(1, min(100, window.count)))
                DispatchQueue.main.async { self.elapsed = el; self.liveCadence = cad; self.liveSteps = steps; self.liveSway = sway }
            }
            if el >= Self.maxWalkSeconds, !autoStopping { autoStopping = true; DispatchQueue.main.async { self.stopWalkSession() } }

        case .balance:
            balanceBuffer.append(s)
            guard let first = balanceBuffer.first else { return }
            let el = s.t - first.t
            if s.t - lastLiveUpdate > 0.25 {
                lastLiveUpdate = s.t
                let sway = balanceBuffer.suffix(50).map { $0.horizontalGyro }.reduce(0, +) / Double(min(50, balanceBuffer.count))
                DispatchQueue.main.async { self.elapsed = el; self.liveSway = sway }
            }
            if el >= Self.balanceTestSeconds { finishBalance() }

        case .idle, .countdown:
            passive(s)
        }
    }

    private func estimateSteps(_ buf: [MotionSample]) -> Int {
        guard buf.count > 20, let f = buf.first, let l = buf.last else { return 0 }
        let rate = Double(buf.count) / max(l.t - f.t, 0.1)
        let v = GaitAnalysisEngine.movingAverage(buf.map { $0.vertical }, window: max(3, Int(rate * GaitConfig.smoothingWindowSeconds)))
        return GaitAnalysisEngine.detectPeaks(v, times: buf.map { $0.t }).count
    }

    private func finishBalance() {
        let samples = balanceBuffer
        modeQ = .idle; balanceBuffer = []
        let result = GaitAnalysisEngine.analyzeStanding(samples)
        DispatchQueue.main.async {
            self.mode = .idle
            switch result {
            case .success(let m): self.complete(balance: m)
            case .failure(let e): self.errorMessage = e.errorDescription
            }
        }
    }

    // MARK: Optional passive capture (OFF by default; phone placement unknown)
    private func passive(_ s: MotionSample) {
        // only used when the iPhone cannot record in the background (BackgroundGaitService covers everything else)
        guard autoCapture, !BackgroundGaitService.shared.recorderAvailable, !MotionManager.shared.isLowPowerSnapshot else { autoBuffer = []; return }
        if MotionManager.shared.activitySnapshot == .walking {
            autoBuffer.append(s)
            if let f = autoBuffer.first, s.t - f.t >= 60 { flushAuto() }
        } else if !autoBuffer.isEmpty {
            flushAuto()
        }
    }

    private func flushAuto() {
        let samples = autoBuffer; autoBuffer = []
        guard Date().timeIntervalSince(lastAutoSave) > 120,
              case .success(let m) = GaitAnalysisEngine.analyzeWalking(samples, placement: .pocket) else { return }   // unknown placement: no sway
        lastAutoSave = Date()
        DispatchQueue.main.async { self.complete(walk: m, type: "auto") }
    }

    // MARK: Persist + notify (main thread)
    private func complete(walk m: GaitMetrics, type: String) {
        lastGait = m
        repo.saveGait(type: type, metrics: m)
        DailyScoreService.shared.refreshFromStore()
        refreshToday()
        // Alerts only for deliberate sessions (auto capture may be a phone in a pocket)
        if m.anomaly && type == "walk" {
            NotificationManager.shared.sendGaitAnomaly(
                title: "Gait irregularity detected",
                detail: String(format: "Gait score %.0f/100, lateral sway %.2f rad/s.", m.gaitScore, m.lateralSway))
        }
    }

    private func complete(balance m: BalanceMetrics) {
        lastBalance = m
        repo.saveBalance(m)
        DailyScoreService.shared.refreshFromStore()
        refreshToday()
        if m.unstable {
            NotificationManager.shared.sendGaitAnomaly(
                title: "Balance instability detected",
                detail: String(format: "Balance stability %.0f/100 during your standing test.", m.balanceScore))
        }
    }
}
