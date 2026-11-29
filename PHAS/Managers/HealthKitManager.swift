import HealthKit
import Combine
import SwiftUI

// MARK: - Allowed profile ranges (used by Profile steppers, BMI, step goal)
enum ProfileLimits {
    static let age = 10...100
    static let height = 100...230     // cm
    static let weight = 20...250      // kg
    static func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
    /// Repairs out-of-range values saved by older versions (e.g. weight 1 kg).
    static func sanitizeStored() {
        let d = UserDefaults.standard
        for (k, r) in [("userAge", age), ("userHeight", height), ("userWeight", weight)] {
            let v = d.integer(forKey: k)
            if v != 0 && !r.contains(v) { d.set(clamp(v, r), forKey: k) }
        }
    }
}

// MARK: - HealthKit Manager
class HealthKitManager: ObservableObject {
    static let shared = HealthKitManager()

    private let healthStore = HKHealthStore()
    private var observerQuery: HKObserverQuery?

    // MARK: Published Properties (live data)
    @Published var stepCount: Int = 0
    @Published var activeCalories: Double = 0
    @Published var activeMinutes: Int = 0
    @Published var walkingSpeed: Double = 0
    @Published var walkingAsymmetry: Double = 0      // % difference L/R
    @Published var walkingDoubleSupportTime: Double = 0
    @Published var stairAscentSpeed: Double = 0
    @Published var sleepHours: Double = 0
    @Published var weeklySteps: [Double] = Array(repeating: 0, count: 7)
    @Published var weeklyHealthScores: [Double] = Array(repeating: 0, count: 7)
    @Published var weeklyCalories: [Double] = Array(repeating: 0, count: 7)
    // Results from the Gait / Balance / Sleep modules (real stored sessions, nil = not measured yet)
    @Published var gaitScoreToday: Double?
    @Published var balanceScoreToday: Double?
    @Published var gaitSymmetryToday: Double?
    @Published var sleepEnvScoreToday: Double?
    @Published var monitorSleepQuality: Double?
    @Published var monitorSleepHours: Double?
    @Published var monitorAvgNoise: Double?
    @Published var isAuthorized = false
    @Published var authorizationStatus: String = "Not Requested"

    // ── Profile vars ──────────────────────────────────────────────
    @Published var profileAge:    Int = 22
    @Published var profileHeight: Int = 175
    @Published var profileWeight: Int = 70

    // stepGoal reads directly from UserDefaults every time — always fresh
    var stepGoal: Int {
        let age    = UserDefaults.standard.integer(forKey: "userAge")
        let height = UserDefaults.standard.integer(forKey: "userHeight")
        let weight = UserDefaults.standard.integer(forKey: "userWeight")
        let a = age    > 0 ? age    : 22
        let h = height > 0 ? height : 175
        let w = weight > 0 ? weight : 70
        return computeGoal(age: a, height: h, weight: w)
    }

    // MARK: - Init
    private init() {
        let age    = UserDefaults.standard.integer(forKey: "userAge")
        let height = UserDefaults.standard.integer(forKey: "userHeight")
        let weight = UserDefaults.standard.integer(forKey: "userWeight")
        profileAge    = age    > 0 ? age    : 22
        profileHeight = height > 0 ? height : 175
        profileWeight = weight > 0 ? weight : 70
    }
    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.quantityType(forIdentifier: .stepCount)!,
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)!,
            HKObjectType.quantityType(forIdentifier: .appleExerciseTime)!,
            HKObjectType.quantityType(forIdentifier: .walkingSpeed)!,
            HKObjectType.quantityType(forIdentifier: .walkingAsymmetryPercentage)!,
            HKObjectType.quantityType(forIdentifier: .walkingDoubleSupportPercentage)!,
            HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        ]
        if let stairType = HKObjectType.quantityType(forIdentifier: .stairAscentSpeed) {
            types.insert(stairType)
        }
        return types
    }

    // MARK: Request Authorization
    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else {
            authorizationStatus = "HealthKit not available"
            return
        }

        healthStore.requestAuthorization(toShare: nil, read: readTypes) { [weak self] success, error in
            DispatchQueue.main.async {
                if success {
                    self?.isAuthorized = true
                    self?.authorizationStatus = "Authorized"
                    self?.fetchAllData()
                    self?.startObservers()
                } else {
                    self?.authorizationStatus = "Denied"
                }
            }
        }
    }

    // MARK: Fetch All Data
    func fetchAllData() {
        fetchSteps()
        fetchActiveCalories()
        fetchActiveMinutes()
        fetchWalkingMetrics()
        fetchSleep()
        fetchWeeklyData()
    }

    // MARK: - Steps
    func fetchSteps() {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { [weak self] _, result, _ in
            DispatchQueue.main.async {
                self?.stepCount = Int(result?.sumQuantity()?.doubleValue(for: .count()) ?? 0)
            }
        }
        healthStore.execute(query)
    }

    // MARK: - Active Calories
    func fetchActiveCalories() {
        guard let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { [weak self] _, result, _ in
            DispatchQueue.main.async {
                self?.activeCalories = result?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
            }
        }
        healthStore.execute(query)
    }

    // MARK: - Active minutes = max(Apple exercise minutes, minutes the iPhone's motion chip saw you walking/running/cycling)
    private var healthExerciseMinutes = 0
    private var motionActiveMinutes = 0

    func updateMotionActiveMinutes(_ minutes: Int) {
        motionActiveMinutes = minutes
        recomputeActiveMinutes()
    }
    private func recomputeActiveMinutes() { activeMinutes = max(healthExerciseMinutes, motionActiveMinutes) }

    // MARK: - Exercise Minutes
    func fetchActiveMinutes() {
        guard let type = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime) else { return }
        let now = Date()
        let start = Calendar.current.startOfDay(for: now)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { [weak self] _, result, _ in
            DispatchQueue.main.async {
                self?.healthExerciseMinutes = Int(result?.sumQuantity()?.doubleValue(for: .minute()) ?? 0)
                self?.recomputeActiveMinutes()
            }
        }
        healthStore.execute(query)
    }

    // MARK: - Walking Metrics (Mobility)
    func fetchWalkingMetrics() {
        // Walking Speed
        if let speedType = HKQuantityType.quantityType(forIdentifier: .walkingSpeed) {
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: speedType, predicate: nil, limit: 1, sortDescriptors: [sort]) { [weak self] _, samples, _ in
                DispatchQueue.main.async {
                    if let s = samples?.first as? HKQuantitySample {
                        self?.walkingSpeed = s.quantity.doubleValue(for: HKUnit.meter().unitDivided(by: .second()))
                    }
                }
            }
            healthStore.execute(q)
        }

        // Walking Asymmetry
        if let asymType = HKQuantityType.quantityType(forIdentifier: .walkingAsymmetryPercentage) {
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: asymType, predicate: nil, limit: 1, sortDescriptors: [sort]) { [weak self] _, samples, _ in
                DispatchQueue.main.async {
                    if let s = samples?.first as? HKQuantitySample {
                        self?.walkingAsymmetry = s.quantity.doubleValue(for: .percent()) * 100
                    }
                }
            }
            healthStore.execute(q)
        }

        // Walking Double Support
        if let dsType = HKQuantityType.quantityType(forIdentifier: .walkingDoubleSupportPercentage) {
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
            let q = HKSampleQuery(sampleType: dsType, predicate: nil, limit: 1, sortDescriptors: [sort]) { [weak self] _, samples, _ in
                DispatchQueue.main.async {
                    if let s = samples?.first as? HKQuantitySample {
                        self?.walkingDoubleSupportTime = s.quantity.doubleValue(for: .percent()) * 100
                    }
                }
            }
            healthStore.execute(q)
        }
    }

    // MARK: - Sleep (iPhone Sleep Schedule "In Bed" or any "Asleep" samples; no sleep stages)
    func fetchSleep() {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return }
        // Only last night (starting after 18:00 yesterday). Starting at 00:00 yesterday would also add the night before.
        let cal = Calendar.current
        let yesterday = cal.date(bySettingHour: 18, minute: 0, second: 0, of: cal.date(byAdding: .day, value: -1, to: Date())!)!
        let predicate = HKQuery.predicateForSamples(withStart: yesterday, end: Date(), options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [sort]) { [weak self] _, samples, _ in
            DispatchQueue.main.async {
                guard let samples = samples as? [HKCategorySample] else { return }
                var asleep: [(Date, Date)] = [], inBed: [(Date, Date)] = []
                for s in samples {
                    switch HKCategoryValueSleepAnalysis(rawValue: s.value) {
                    case .inBed: inBed.append((s.startDate, s.endDate))
                    case .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM: asleep.append((s.startDate, s.endDate))
                    default: break
                    }
                }
                // merge overlapping intervals so two sources are not double counted
                func total(_ iv: [(Date, Date)]) -> Double {
                    var merged: [(Date, Date)] = []
                    for x in iv.sorted(by: { $0.0 < $1.0 }) {
                        if let l = merged.last, x.0 <= l.1 { merged[merged.count - 1].1 = max(l.1, x.1) } else { merged.append(x) }
                    }
                    return merged.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 3600
                }
                let a = total(asleep)
                self?.sleepHours = a > 0 ? a : total(inBed)
            }
        }
        healthStore.execute(query)
    }

    // MARK: - Weekly Steps
    func fetchWeeklyData() {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        var components = DateComponents()
        components.day = 1
        let cal = Calendar.current
        let anchorDate = cal.startOfDay(for: Date())
        let startDate = cal.date(byAdding: .day, value: -6, to: anchorDate)!
        let query = HKStatisticsCollectionQuery(
            quantityType: type,
            quantitySamplePredicate: nil,
            options: .cumulativeSum,
            anchorDate: anchorDate,
            intervalComponents: components
        )
        query.initialResultsHandler = { [weak self] _, results, _ in
            guard let self = self else { return }
            var steps = [Double](repeating: 0, count: 7)
            var idx = 0
            let cal = Calendar.current
            let today = cal.startOfDay(for: Date())
            results?.enumerateStatistics(from: startDate, to: Date()) { stat, _ in
                // Map each stat day to position 0-6 (oldest→newest)
                let dayOffset = cal.dateComponents([.day], from: startDate, to: stat.startDate).day ?? 0
                let i = min(max(dayOffset, 0), 6)
                steps[i] = stat.sumQuantity()?.doubleValue(for: .count()) ?? 0
                idx += 1
            }
            // Always override today's slot with the live step count for accuracy
            DispatchQueue.main.async {
                steps[6] = Double(max(self.stepCount, Int(steps[6])))
                self.weeklySteps = steps
            }
        }
        healthStore.execute(query)
    }

    // MARK: - Live Observers (background updates)
    private func startObservers() {
        guard let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        let observer = HKObserverQuery(sampleType: stepType, predicate: nil) { [weak self] _, _, _ in
            self?.fetchSteps()
            self?.fetchActiveCalories()
            self?.fetchActiveMinutes()
            // Keep today's bar in weekly chart in sync
            DispatchQueue.main.async {
                if var steps = self?.weeklySteps, let live = self?.stepCount {
                    steps[6] = Double(max(live, Int(steps[6])))
                    self?.weeklySteps = steps
                }
            }
        }
        observerQuery = observer
        healthStore.execute(observer)
        healthStore.enableBackgroundDelivery(for: stepType, frequency: .immediate) { _, _ in }
    }

    // MARK: - Step Goal calculation
    func computeGoal(age ageIn: Int, height heightIn: Int, weight weightIn: Int) -> Int {
        let age = ProfileLimits.clamp(ageIn, ProfileLimits.age)
        let height = ProfileLimits.clamp(heightIn, ProfileLimits.height)
        let weight = ProfileLimits.clamp(weightIn, ProfileLimits.weight)
        let h = Double(height) / 100.0
        let bmi = Double(weight) / (h * h)
        var base: Int
        switch age {
        case 60...:   base = 7000
        case 50..<60: base = 8000
        case 40..<50: base = 9000
        default:      base = 10000
        }
        // Overweight / obese: a HIGHER goal (+10 %, max 12 000) because more walking supports weight management.
        // Underweight: slightly lower (-10 %) so the goal does not push calorie burn too far.
        if bmi >= 25       { base = min(Int(Double(base) * 1.10), 12000) }
        else if bmi < 18.5 { base = Int(Double(base) * 0.90) }

        let bal = balanceScoreToday ?? 100
        if walkingAsymmetry > 10 || bal < 60 {
            base = min(base, 6000)
        } else if walkingAsymmetry > 5 || bal < 75 {
            base = min(base, Int(Double(base) * 0.85))
        }
        return (base / 500) * 500
    }

    func recalculateStepGoal() { } // kept for compatibility

    /// At midnight the numbers on screen still belong to yesterday: clear them before today's first save.
    func resetForNewDay() {
        stepCount = 0; activeCalories = 0
        healthExerciseMinutes = 0; motionActiveMinutes = 0; activeMinutes = 0
        fetchAllData()
    }

    // MARK: - Daily Health Score (SRDS: Steps 25 / Activity 25 / Gait 20 / Sleep env 15 / Balance 15)
    var stepScoreToday: Double { min(Double(stepCount) / Double(max(stepGoal, 1)), 1) * 100 }
    var activityScoreToday: Double { min(Double(activeMinutes) / 30.0, 1) * 100 }

    /// Components not measured yet are left out and the remaining weights are re-normalised
    /// (no invented "neutral 50" values).
    var healthScore: Double {
        var parts: [(Double, Double)] = [(stepScoreToday, 0.25), (activityScoreToday, 0.25)]
        if let g = gaitScoreToday { parts.append((g, 0.20)) }
        if let s = sleepEnvScoreToday { parts.append((s, 0.15)) }
        if let b = balanceScoreToday { parts.append((b, 0.15)) }
        let w = parts.reduce(0) { $0 + $1.1 }
        return (parts.reduce(0) { $0 + $1.0 * $1.1 } / w).rounded()
    }

    var scoreCategory: String {
        switch healthScore { case 80...: return "Excellent"; case 60...: return "Good"; case 40...: return "Fair"; default: return "Poor" }
    }

    /// HealthKit asymmetry → symmetry %. nil until the iPhone has produced a sample.
    var symmetryScore: Double? { walkingAsymmetry > 0 ? max(0, 100 - walkingAsymmetry * 2) : nil }

    var displaySleepHours: Double { sleepHours > 0 ? sleepHours : (monitorSleepHours ?? 0) }

    var sleepQualityPercent: Double {
        if sleepHours > 0 { return min(sleepHours / 8.0, 1.0) * 100 }   // duration score
        return monitorSleepQuality ?? 0
    }

    var energyLevel: String {
        let score = healthScore
        if score >= 75 { return "High" }
        if score >= 50 { return "Medium" }
        return "Low"
    }

    var fallRisk: String {
        guard let b = balanceScoreToday ?? gaitScoreToday else { return "Not assessed" }
        let worst = min(b, gaitScoreToday ?? b, balanceScoreToday ?? b)
        if worst >= 75 { return "Low" }
        if worst >= 55 { return "Moderate" }
        return "High"
    }

    // MARK: - Real daily history (steps, exercise minutes, calories) for Patterns / Reports / Charts
    struct HKDay { var steps = 0.0; var activeMinutes = 0.0; var calories = 0.0 }

    func fetchDailyHistory(days: Int, completion: @escaping ([Date: HKDay]) -> Void) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -(days - 1), to: today)!
        let group = DispatchGroup()
        var steps: [Date: Double] = [:], mins: [Date: Double] = [:], cals: [Date: Double] = [:]

        func collect(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ store: @escaping ([Date: Double]) -> Void) {
            guard let type = HKQuantityType.quantityType(forIdentifier: id) else { return }
            group.enter()
            let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: nil,
                                                options: .cumulativeSum, anchorDate: today,
                                                intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, results, _ in
                var d: [Date: Double] = [:]
                results?.enumerateStatistics(from: start, to: Date()) { st, _ in
                    d[cal.startOfDay(for: st.startDate)] = st.sumQuantity()?.doubleValue(for: unit) ?? 0
                }
                store(d); group.leave()
            }
            healthStore.execute(q)
        }
        guard HKHealthStore.isHealthDataAvailable() else { completion([:]); return }
        collect(.stepCount, .count()) { steps = $0 }
        collect(.appleExerciseTime, .minute()) { mins = $0 }
        collect(.activeEnergyBurned, .kilocalorie()) { cals = $0 }
        group.notify(queue: .global()) {
            var out: [Date: HKDay] = [:]
            for k in Set(steps.keys).union(mins.keys).union(cals.keys) {
                out[k] = HKDay(steps: steps[k] ?? 0, activeMinutes: mins[k] ?? 0, calories: cals[k] ?? 0)
            }
            completion(out)
        }
    }
}
