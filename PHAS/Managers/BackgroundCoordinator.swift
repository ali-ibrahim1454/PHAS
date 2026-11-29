import CoreData
import Foundation
import CoreMotion
import BackgroundTasks
import UIKit

/// One place that runs every piece of PHAS work that must keep going when the app is not on screen.
///
/// iOS only lets a closed app run for a short time now and then (background refresh, about every 30+ minutes,
/// decided by iOS) — so every job here is "catch up on everything since last time":
///   1. gait & balance  – analyse the walks the iPhone recorded (BackgroundGaitService)
///   2. sleep           – estimate a night PHAS could not record from the motion history
///   3. daily record    – steps / active minutes / health score saved for the Reports and Patterns
///   4. activity alerts – daily step goal reached, 60 minutes without moving
///   5. patterns        – weekly pattern refresh (only while the phone is unlocked, HealthKit is locked otherwise)
final class BackgroundCoordinator {
    static let shared = BackgroundCoordinator()
    static let taskID = "com.phas.refresh"

    private let pedometer = CMPedometer()
    private let activityManager = CMMotionActivityManager()
    private var timer: Timer?
    private var running = false

    static let alertsKey = "activityAlertsEnabled"
    private var alertsEnabled: Bool { UserDefaults.standard.object(forKey: Self.alertsKey) as? Bool ?? true }

    // MARK: Registration (call once in PHASApp.init)
    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.taskID, using: nil) { [weak self] task in
            guard let self = self else { task.setTaskCompleted(success: false); return }
            self.scheduleRefresh()
            self.runAll(maxSeconds: 20) { task.setTaskCompleted(success: true) }
        }
    }

    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Foreground side
    func start() {
        scheduleRefresh()
        BackgroundGaitService.shared.start()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            self?.runAll(maxSeconds: 30, completion: nil)
        }
        runAll(maxSeconds: 30, completion: nil)
    }

    // MARK: All jobs
    func runAll(maxSeconds: TimeInterval, completion: (() -> Void)?) {
        DispatchQueue.main.async {
            guard !self.running else { completion?(); return }
            self.running = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { self.running = false }   // never stay locked if a job hangs
            let group = DispatchGroup()

            group.enter()
            BackgroundGaitService.shared.analyzePending(maxSeconds: maxSeconds) { group.leave() }

            SleepMonitorManager.shared.recoverMissedNight()

            group.enter()
            self.refreshDailyRecord { group.leave() }

            self.checkInactivity()

            // HealthKit cannot be read while the phone is locked
            if UIApplication.shared.isProtectedDataAvailable {
                PatternDetectionService.shared.autoRefreshIfNeeded(notify: true)
            }

            group.notify(queue: .main) { self.running = false; completion?() }
        }
    }

    // MARK: 3. Daily record + goal notification
    private func refreshDailyRecord(_ done: @escaping () -> Void) {
        guard CMPedometer.isStepCountingAvailable() else { done(); return }
        let hk = HealthKitManager.shared
        pedometer.queryPedometerData(from: Calendar.current.startOfDay(for: Date()), to: Date()) { data, _ in
            DispatchQueue.main.async {
                MotionManager.shared.refreshSedentary()                 // also updates today's active minutes
                if UIApplication.shared.isProtectedDataAvailable { hk.fetchAllData() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    // the pedometer works while the phone is locked: never let a locked HealthKit lower the count
                    if let s = data?.numberOfSteps.intValue, s > hk.stepCount { hk.stepCount = s }
                    DailyScoreService.shared.saveToday()
                    if self.alertsEnabled, hk.stepCount >= hk.stepGoal, hk.stepGoal > 0 {
                        NotificationManager.shared.sendGoalReached(steps: hk.stepCount, goal: hk.stepGoal)
                    }
                    done()
                }
            }
        }
    }

    // MARK: 4. Inactivity (no walking/running/cycling/driving for 60 minutes, 08:00–21:00, not during sleep monitoring)
    private func checkInactivity() {
        guard alertsEnabled, CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        guard (8..<21).contains(hour), SleepMonitorManager.shared.state == .awake else { return }
        let cutoff = now.addingTimeInterval(-60 * 60)
        activityManager.queryActivityStarting(from: now.addingTimeInterval(-90 * 60), to: now, to: .main) { acts, _ in
            guard let acts = acts, let first = acts.first, first.startDate <= cutoff else { return }   // history must cover the full hour
            var moved = false, stationary = false
            for (i, a) in acts.enumerated() {
                let end = i + 1 < acts.count ? acts[i + 1].startDate : now
                guard end > cutoff else { continue }
                if a.walking || a.running || a.cycling || a.automotive { moved = true }
                if a.stationary { stationary = true }
            }
            if stationary && !moved { NotificationManager.shared.sendInactivity() }
        }
    }
}
