import Foundation
import CoreData
import SwiftUI

/// Pulls today's real gait/balance/sleep results out of CoreData into HealthKitManager
/// (so the SRDS Daily Health Score updates live) and persists one HealthSession per day.
final class DailyScoreService {
    static let shared = DailyScoreService()
    private var timer: Timer?
    private var repo: HealthRepository { HealthRepository(context: PersistenceController.shared.container.viewContext) }

    func start() {
        refreshFromStore()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.saveToday() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.saveToday() }
    }

    func refreshFromStore() {
        let hk = HealthKitManager.shared
        let g = repo.todayGaitAggregate()
        hk.gaitScoreToday = g.gaitScore
        hk.balanceScoreToday = g.balanceScore
        hk.gaitSymmetryToday = g.stepSymmetry
        if let night = repo.todaySleepRecord() {
            hk.sleepEnvScoreToday = night.sleepEnvScore >= 0 ? night.sleepEnvScore : nil
            hk.monitorSleepQuality = night.sleepQualityScore >= 0 ? night.sleepQualityScore : nil
            hk.monitorSleepHours = night.sleepDurationHours > 0 ? night.sleepDurationHours : nil
            hk.monitorAvgNoise = night.sampleCount > 0 ? night.avgNoiseLevel : nil
        } else {
            hk.sleepEnvScoreToday = nil; hk.monitorSleepQuality = nil
            hk.monitorSleepHours = nil; hk.monitorAvgNoise = nil
        }
    }

    private var lastDay = Calendar.current.startOfDay(for: Date())

    func saveToday() {
        let today = Calendar.current.startOfDay(for: Date())
        if today != lastDay {            // new day: do not save yesterday's totals under today's date
            lastDay = today
            HealthKitManager.shared.resetForNewDay()
            refreshFromStore()
            return
        }
        refreshFromStore()
        let hk = HealthKitManager.shared
        repo.saveSession(.init(
            steps: hk.stepCount, activeMinutes: hk.activeMinutes, calories: hk.activeCalories,
            sleepQuality: hk.sleepQualityPercent, sleepDuration: hk.displaySleepHours,
            healthScore: hk.healthScore, activityScore: hk.activityScoreToday,
            gaitScore: hk.gaitScoreToday, balanceScore: hk.balanceScoreToday,
            sleepEnvScore: hk.sleepEnvScoreToday, walkingSymmetry: hk.gaitSymmetryToday,
            noiseLevel: hk.monitorAvgNoise, energyLevel: hk.energyLevel, fallRisk: hk.fallRisk))
    }
}
